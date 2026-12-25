# 美術資產點數 ledger

英雄 3D 模型（Tripo）與參考圖／材質（Grok）的每一次生成都記在這裡。新紀錄加在表格最下面。

規則（使用者指示）：

- Tripo 以省點數為原則：預設選最便宜的版本與選項；某一步省不掉（例如只有某版本能綁骨或匯出可用模型）才用較貴選項，並寫明原因。
- 不購買點數、訂閱或任何付費方案；不改帳號設定。點數用完就停下回報。
- Grok 不需省，以品質為準（只記錄，不設上限）。
- 不為了挑選多生候選；確定不能用才重生，並寫下原因。

## Tripo 定價（實際在網站上看到的數字）

2026-10-27 在 studio.tripo3d.ai「3D 工作台 → 模型 → 高精度模型」逐項切換選項，看生成按鈕上的點數（帳號 nobugg01，切換前 7455 點）。單張圖與多視角（前／左／右／後，訂閱專享）價格相同。

| 選項 | 點數 |
|---|---|
| 只生幾何（關閉紋理生成），H3.0 或 H2.5 | 15 |
| + 紋理 2K | +10（25） |
| + PBR | +5 |
| 紋理 4K（取代 2K） | +10 |
| 8K 貼圖 | +10 |
| 四邊面拓撲（取代三角面） | +5 |
| AI 模型 H3.1「最高质量」（取代 H3.0／H2.5） | +15 |
| 去光處理、面數控制（三角面 500–2,000,000） | 不加價 |

網站預設（H3.1、4K、PBR、8K 開）是 65 點。英雄採用 **25 點**：H3.0、紋理 2K、去光開、PBR 關、三角面 30,000、多視角（正＋背）。紋理不能省：遠鏡頭辨識靠配色。綁骨／動畫的點數見紀錄表。

注意：第三方評測提到 Tripo 免費方案的輸出不可商用、需 Professional 方案才可用於遊戲。實際授權條款要在網站上確認，記在下方「待決定」。

## 紀錄

| 日期 | 服務 | 資產 | 選項 | 消耗點數 | 剩餘點數 | 檔案 | 備註 |
|---|---|---|---|---|---|---|---|
| 2026-10-27 | Grok Build CLI（image_gen，訂閱制） | saika_magoichi 全身正面 A-pose 參考圖 | aspect 2:3，淺灰單色背景 | 不另計費 | — | scratchpad `tripo/grok/saika_magoichi-a1/saika_magoichi_front.png` | 一次可用，外觀與頭像／載入圖一致 |
| 2026-10-27 | Grok Build CLI | saika_magoichi 側面、背面 | 同上，以正面為外觀依據 | 不另計費 | — | `saika_magoichi-{side,back}-a1/` | 可用；側面手臂自然下垂（側視本來看不出 A-pose 外展） |
| 2026-10-27 | Grok Build CLI | 其餘 7 位正／側／背 21 張 | 同上 | 不另計費 | — | `<hero>-{front,side,back}-a1/` | 9 張退回重生（見下） |
| 2026-10-27 | Grok Build CLI | 重生 9 張 | prompt 加「背景滿版、無白邊」，側面加「雙手自然下垂、不朝前伸」 | 不另計費 | — | `<hero>-<view>-a2/` | 退回原因：oichi 正／背、murakami 正／背、date 正、omatsu 背、asai 背有白邊或內框；asai 側、date 側手臂朝前伸直。重生後全部可用 |
| 2026-10-27 | Tripo（studio，image-to-3D） | saika_magoichi 模型 | 多視角（只上傳正＋背：側面圖手臂下垂、槍托位置與正背不一致）、H3.0、2K、去光、PBR 關、三角面上限 30,000 | 25 | 7430 | 任務 `525d1fe9-8c4d-4695-97fa-25f68cec4d29` | 一次可用：29,258 面／18,345 頂點，步槍、紅頭巾、紅圍巾、黑紅具足都在 |
| 2026-10-27 | Tripo（自動綁定） | saika_magoichi 骨架 | 人形，骨骼預設 UE5 Mannequin（另有 ActorCore／Mixamo／VRM 1.0／Unity Humanoid） | 20 | 7410 | 同任務 | 骨頭名稱為 UE5 Mannequin（root、pelvis、spine_01…），FBX 61 個 LimbNode |
| 2026-10-27 | Tripo（匯出） | saika_magoichi FBX | FBX（Mixamo 版）、紋理 2K、匯出骨骼 | 0 | 7410 | `TripoV1/saika_magoichi/saika_magoichi.fbx`（下載為 zip：FBX＋`.fbm/` basecolor PNG，貼圖也嵌在 FBX 內） | 匯出不扣點；FBX 另有 Blender／3dsmax 版 |
| 2026-10-27 | Tripo（image-to-3D＋自動綁定＋匯出） | date_masamune | 同 saika：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；人形 UE5 Mannequin；FBX Mixamo 版 | 25＋20＋0 | — | 任務 `23c9cfe0-df0d-4f82-9504-eb48a3b84004` | 一次可用：29,230 面；眼罩、月牙前立、紺色具足 |
| 2026-10-27 | Tripo | omatsu | 同上 | 25＋20＋0 | — | `7067e150-01c7-407a-8e10-66de5948c03f` | 一次可用：28,776 面；淺藍和服、扇子 |
| 2026-10-27 | Tripo | oichi | 同上 | 25＋20＋0 | — | `e2562af8-1250-4154-8b40-72cf59f2ab9a` | 一次可用：28,638 面；粉白振袖、長髮。綁骨約 2 分鐘，比其他人久 |
| 2026-10-27 | Tripo | inahime | 同上 | 25＋20＋0 | — | `f0fae2b4-706f-4684-96f5-df54d4527b77` | 一次可用：28,277 面；綠衣、背弓（弓弦有重影，遠鏡頭看不出） |
| 2026-10-27 | Tripo | asai_nagamasa | 同上 | 25＋20＋0 | — | `ec69d301-d067-471d-a59f-a7c40b9ebb4f` | 一次可用：29,260 面；藍黑具足、白披風。第一次按生成沒送出（沒扣點），重新上傳後才成功 |
| 2026-10-27 | Tripo | murakami_yoshikiyo | 同上 | 25＋20＋0 | — | `18aa9d5a-0bd9-4fdc-9c7b-8996b8e827e3` | 一次可用：28,441 面；赤具足、背斧 |
| 2026-10-27 | Tripo | tamako | 同上 | 25＋20＋0 | 7095 | `90d1c6e2-2ed6-4061-9288-061b52d49770` | 一次可用：28,626 面；紫色短和服、背箭筒 |

| 2026-10-27 | 建置期上色（lua-host `png_recolor`，不用 Tripo／Grok） | oichi 變體 `sakura` | manifest `recolor`：色相 330–15° 且飽和度 ≤ 0.45、亮度 ≥ 0.5 的粉色，以及飽和度 ≤ 0.08、亮度 ≥ 0.7 的白色，都改成色相 345°（緋紅粉），飽和度 0.45–0.5 起跳 | 0 | 7095 | `/Game/Omoba/Characters/TripoVariantsV1/oichi/`（貼圖＋複製的材質）；原始貼圖與英雄資產不動 | 遠鏡頭下和阿松的白衣混淆。改了 2048² 中的 293 萬個像素，金色腰帶、黑髮、膚色都不動。前後對照：`.ai-collab/tripo-recolor/omatsu_oichi_before_after.png` |

| 2026-10-27 | Grok Build CLI | 塔、主堡、抑制塔參考圖（各 1 張） | aspect 1:1，45° 俯視三分之二視角，米白瓦片與旗幟（之後做陣營上色） | 不另計費 | — | `omfue/SourceArt/Structures/TripoStaticV1/<id>/reference/` | 一次可用 |
| 2026-10-27 | Tripo（image-to-3D，單張圖，不綁骨） | tower_yagura、castle_keep、shrine_gate | H3.0、2K、去光、PBR 關、三角面 30,000；FBX 匯出 | 3 × 25 = 75 | 5520 | 任務 `bf4870c5…`、`3fd7d7d9…`、`a07bb0f9…` | 一次可用：27,943／27,364／27,589 面。**開始前帳號是 5595，不是上次結束時的 7095**：有 1500 點被別處用掉（資產列表多了家具類模型），不是本 session 花的 |
| 2026-10-27 | 建置期上色 | 3 個建築 × 友方／敵方 | 米白（飽和度 ≤ 0.22、亮度 ≥ 0.62）改成藍（215°）或紅（0°） | 0 | 5520 | `/Game/Omoba/Structures/TripoStaticVariantsV1/` | 每個建築改了約 1/4 的像素 |

| 2026-10-27 | Grok Build CLI | 近戰兵、遠程兵、攻城兵 正＋背各 1 張 | 2:3 A-pose，米白布料（之後做陣營上色），武器背在身上 | 不另計費 | — | `TripoV1/minion_*/reference/` | 遠程兵背面第一次畫成 T-pose，重生 1 次（a2） |
| 2026-10-27 | Tripo（image-to-3D＋自動綁定＋匯出） | minion_ashigaru、minion_archer、minion_siege | 同英雄：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；UE5 Mannequin；FBX Mixamo 版 | 3 × 45 = 135 | 4890 | `b25fe845…`、`a09945e0…`、`cb057ce0…` | 一次可用。**開始前帳號是 5025，不是階段 1 結束時的 5520**：又有 495 點被別處用掉，不是本 session 花的 |
| 2026-10-27 | 建置期上色 | 3 種兵 × 友方／敵方 | 米白（飽和度 ≤ 0.22、亮度 ≥ 0.5）改成藍（215°）或紅（0°） | 0 | 4890 | `/Game/Omoba/Characters/TripoVariantsV1/minion_*/` | 超級兵直接用近戰兵放大（115 單位），沒有另外生成 |
| 2026-10-27 | Grok Build CLI | 河童、天狗、鬼 正＋背各 1 張 | 2:3 A-pose，中立配色（苔綠、赭黃、暗紫；天狗只有臉上的面具是紅的），武器背在身上 | 不另計費 | — | `TripoV1/jungle_*/reference/` | 一次可用 |
| 2026-10-27 | Tripo（image-to-3D＋自動綁定＋匯出） | jungle_kappa、jungle_tengu、jungle_oni | 同小兵：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；UE5 Mannequin；FBX Mixamo 版 | 3 × 45 = 135 | 4755 | `5afa88b6…`、`ade18bb4…`、`e30d1c8d…` | 一次可用，開始時 4890（和小兵階段結束時相同）。野怪不分陣營，不做上色變體 |
| 2026-10-27 | Grok Build CLI | 守衛石燈籠參考圖 1 張 | 1:1 三分之四俯角，深灰石材，紙窗和布條是米白（之後做陣營上色） | 不另計費 | — | `TripoStaticV1/ward_lantern/reference/` | 一次可用 |
| 2026-10-27 | Tripo（image-to-3D，單張圖，不綁骨） | ward_lantern（視野守衛） | 同建築：H3.0、2K、去光、PBR 關、三角面 30,000；FBX | 25 | 3230 | `22404334…` | 一次可用，28,188 面。原本守衛在 UE 是預設方塊。**開始前帳號是 3255，不是野怪階段結束時的 4755**：又有 1500 點被別處用掉，資產列表裡出現不是這項工作做的家具模型 |
| 2026-10-27 | Grok Build CLI | honda_tadakatsu（A07 本多忠勝）正、側、背參考圖 | 2:3 A-pose，黑具足、鹿角兜、念珠，長槍斜背在背上、雙手空出 | 不另計費 | — | `TripoV1/honda_tadakatsu/reference/` | 一次可用（a1） |
| 2026-10-27 | Tripo（image-to-3D＋自動綁定＋匯出） | honda_tadakatsu | 同英雄：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；人形 UE5 Mannequin；FBX Mixamo 版 | 25＋20＋0 | 3185 | `a7ec26fe-b0f9-4ed8-b96b-d1d178513907` | 一次可用：29,461 面；開始時 3230（與上次結束相同）。匯入 61 骨；retarget facing 180、參考姿勢誤差 4°、最大 18°（Pistol_Aim_Down） |
| 2026-10-27 | Grok Build CLI | honda_tadakatsu 頭像、載入圖、5 個技能圖示 | 頭像 1:1（1254 PNG）、載入圖 2:3、技能圖示 1:1 | 不另計費 | — | scratchpad `grok/portrait/honda_tadakatsu/`、`grok/out/honda_tadakatsu-a1/`、`grok/abil/a07_*/` | 退回 3 次：頭像 a1 畫中畫（人物在內框裡）；奮起 a1 有較淺的內框、a2 左右有暗色直條。重生後全部可用 |
| 2026-10-27 | Grok Build CLI | sanada_yukimura（B06 真田幸村）正、側、背參考圖 | 2:3 A-pose，朱紅具足、白毛皮披肩、白頭帶，十文字槍斜背在背上、雙手空出 | 不另計費 | — | `TripoV1/sanada_yukimura/reference/` | 一次可用（a1） |
| 2026-10-27 | Tripo（image-to-3D＋自動綁定＋匯出） | sanada_yukimura | 同英雄：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；人形 UE5 Mannequin；FBX Mixamo 版 | 25＋20＋0 | 3140 | `65587f92-d1dd-40ba-a9af-037986e7f260` | 一次可用：29,484 面；開始時 3185（與本多忠勝結束時相同）。背上的槍生成成兩支交叉（正背參考圖的槍方向不同），雙手空出、不影響動畫，沒有重生。匯入 61 骨；retarget facing 180、參考姿勢誤差 3°、最大 20°（Pistol_Aim_Down） |
| 2026-10-28 | Grok Build CLI | 8 位持武器英雄的空手正＋背參考圖（saika、date、murakami、asai、inahime、tamako、honda、sanada） | 以舊正面圖為外觀依據，去掉所有武器、刀鞘、箭筒；雙手張開空手、A-pose | 不另計費 | — | `TripoV1/<id>/reference/`（舊圖移到 `reference/armed_v1/`） | 一次可用 |
| 2026-10-28 | Grok Build CLI | 7 把武器參考圖（katana、matchlock、war_axe、yumi、hankyu、tonbokiri、jumonji） | 3:2 橫放側視，握把在左 | 不另計費 | — | `TripoStaticV1/weapon_*/reference/` | katana 第一次有白邊與內框、matchlock 畫成西式步槍，各重生 1 次 |
| 2026-10-28 | Tripo（image-to-3D＋自動綁定＋匯出） | 上述 8 位的空手身體 | 同英雄：多視角正＋背、H3.0、2K、去光、PBR 關、三角面 30,000；UE5 Mannequin；FBX | 8 × 45 = 360 | — | `9c7b65cb…`、`33458c14…`、`662a8bdc…`、`86c5f0fd…`、`062665cf…`、`7967f819…`、`b2569acf…`、`ef712a92…` | 使用者要求角色和武器分開生成（武器做進身體會讓 rig 和動畫壞掉）。8 位都一次可用、手上沒有東西 |
| 2026-10-28 | Tripo（image-to-3D，單張圖，不綁骨） | 7 把武器 | H3.0、2K、去光、PBR 關、三角面 10,000；FBX | 7 × 25 = 175 | 2525 | `f0664eb1…`（katana，伊達與淺井共用）、`b1925478…`、`844bbcc9…`、`c3f82414…`、`d724955f…`、`127d09d0…`、`f4446d5c…` | 一次可用。開始前帳號是 3060；這批合計 535 點（3060 → 2525） |
| 2026-10-29 | Grok Build CLI（image_gen，訂閱制） | M6 第 1 批：頭像 3（A01 德川家康、B27 小島貞興、C03 島津義弘）、技能圖示 19、特效 cue 參考圖 9 | 頭像與技能圖示 1:1；cue 參考圖 1:1、深灰底、只畫特效 | 不另計費 | — | `omfue/Content/Omoba/UI/gen-{hero,ability}-<id>.png`（256²）、`omfue/SourceArt/CueReferences/gen-cue-<id>.png`（512²）；出處與 prompt 在 `generated-art-v1.json` | 第一輪 31 張中 21 張可用。退回 10 張：內框／畫中畫 8（頭像 3、技能 5）、筆刷邊 1、代幣上像文字的符號 1。照 E092 改成正面描述滿版構圖、拿掉框的負面字，每張同時跑兩個候選（共 20 張），挑沒有框的那張；其中 4 張候選也有框或符文。這次為了少跑幾輪而同時生兩個候選，和上面「不為了挑選多生候選」不一致，第 2 批起改回一次一張 |
| 2026-10-29 | Grok Build CLI（image_gen） | M6 第 2 批：頭像 5（C09、B30、A24、A23、A35）、技能圖示 9、特效 cue 參考圖 4 | 同第 1 批 | 不另計費 | — | 同第 1 批（generated-art-v1.json 共 49 筆） | 第一輪 18 張中 16 張可用，一次只重生一張。c05_thunder_spear：a2 的水面漣漪畫成一塊平面又有框，a3 拿掉漣漪後可用。a16_blood_link 重生 4 次：兩個人影、兩顆心、8 字鏈都畫成內框；a5 把「深藍夜空」背景改成「暗紅黑雲霧填滿整張畫」才沒有框 |
| 2026-10-29 | Grok Build CLI（image_gen） | M6 第 3～9 批：頭像 18、技能圖示 102、特效 cue 參考圖 60 | 同第 1 批；技能圖示背景改成「暴風雲霧填滿整張畫」 | 不另計費 | — | 同第 1 批（generated-art-v1.json 共 229 筆；UI 156 張 21 MB、cue 參考圖 73 張 28 MB） | 第一輪 180 張中 150 張可用，一次只重生一張。連同重生共退回 34 次：內框或邊框 18、符文或像符號的紋樣 12、主題讀錯 3（臉、三角形、鐵砧）、Grok 未呼叫 image_gen 1。b25_finger_of_death、b15_multishot、c19_surprise_raid 各重生 2 次，改成「虛空或霧填滿整張畫」並拿掉次要物件後可用。每次退回的原因都記在索引的 rejected |
| 2026-10-30 | Grok Build CLI（image_gen） | 金袋參考圖 1 張（C06T 豪奪掉在地上的金袋，presentation identity `item_money`） | 1:1 三分之四俯角，棕色麻布袋、繩結、袋口和旁邊有金幣；背景鋪滿整張圖 | 不另計費 | — | `TripoStaticV1/gold_bag/reference/gold_bag_front.jpg`（sha256 `2cc9052f…`） | 第一張有內框，退回；第二張（背景鋪滿整張）可用。依主 session 指示不用 Tripo，這張只當造型參考 |
| 2026-10-30 | 引擎基本形狀（OmPropMeshCommandlet） | 金袋模型 `SM_gold_bag`，以及 3 個顏色材質 `MI_Prop_cloth`、`MI_Prop_rope`、`MI_Prop_gold` | `scripts/prop_meshes.lua` 定義 7 個零件：Sphere、Cylinder、Cone 組成袋身、袋口、繩結和金幣；材質是 `/Engine/BasicShapes/BasicShapeMaterial` 的 Color 實例 | 0 | — | `/Game/Omoba/Props/gold_bag/`、`/Game/Omoba/Props/Materials/` | 第一次是 constant 材質，渲染時還在編譯，看起來是預設格紋；而且法線重算後有稜角。改成 BasicShapeMaterial 實例並保留原法線後可用。world_units 的 `item_money` 使用它（高 30 單位） |
| 2026-10-30 | 引擎基本形狀（OmPropMeshCommandlet） | 變形外觀 `SM_hex_critter`（青蛙），以及 3 個顏色材質 `MI_Prop_frog`、`MI_Prop_eye`、`MI_Prop_pupil` | `scripts/prop_meshes.lua` 定義 10 個 Sphere 零件：身體、頭、眼睛、瞳孔、四隻腳 | 0 | — | `/Game/Omoba/Props/hex_critter/` | 一次可用。任何帶 v3 狀態 `hex` 的單位都換成這隻青蛙（OmStatusLook::ShowsHexForm），高約 70 cm 乘以單位的呈現比例 |
| 2026-10-30 | Grok Build CLI | hattori_hanzo（測試英雄服部半藏）載入圖 | 2:3（832x1248 JPEG，轉成 PNG） | 不另計費 | — | scratchpad `grok/loading/hattori_hanzo-a1/`；`omfue/Content/Omoba/UI/hattori-hanzo-loading-v1.png` | 一次可用：單一蒙面忍者，深藍頭巾只露眼睛，與 nobu 頭像一致；無文字、無邊框 |
| 2026-10-30 | Grok Build CLI | M6 第 1～4 批 33 位英雄的載入圖（kind=loading） | 2:3（832x1248 JPEG，轉成 PNG） | 不另計費 | — | scratchpad `grok/loading/<id>-a1/`；`omfue/Content/Omoba/UI/gen-loading-<id>.png`，`generated-art-v1.json` | 36 張中退回 3 張（風魔小太郎、明智秀滿、菊姬：畫成多人拼貼），重生成中 |
| 2026-10-30 | Grok Build CLI | M6 第 5～9 批 48 位英雄的載入圖＋第 1～4 批重生成 3 張 | 2:3（832x1248 JPEG，轉成 PNG） | 不另計費 | — | scratchpad `grok/loading/<id>-a1|a2/`；`gen-loading-<id>.png` | 50 張中退回 2 張（瑞龍院日秀畫成西式修女、望月千代女的分身畫成蒼白人物），重生成中；第 1～4 批的 3 張重生成後可用 |
| 2026-11-01 | Tripo（image-to-3D＋自動綁定＋匯出） | tokugawa_ieyasu（M6 第 1 批，tripo-order 第 1 位） | 單張正面圖（Grok）、H3.1、2K、去光、PBR 關、三角面、面數上限 10,000；人形綁骨 UE5 Mannequin；FBX Mixamo 2K | 25＋20＋0 | 25,075 | `3e2ba573-81a3-4c41-ae84-f6343fa0b868`；`TripoV1/tokugawa_ieyasu/` | 一次可用：9,715 tris、80 骨（H3.1 多了手指掌骨，auto characterization 會多出 LeftIndexMetacarpal 等骨鏈而對不上動畫庫；manifest 改寫明確的 21 條骨鏈，手指從 _01 開始）。開始前 25,120 點 |
| 2026-11-01 | Tripo | yamagata_masakage（第 2 位） | 同上 | 25＋20＋0 | 25,030 | `1adce7fd-7b50-4621-8774-5daebbdff1b4`；`TripoV1/yamagata_masakage/` | 一次可用：9,383 tris、80 骨；赤備具足，頭盔拿在左手 |
| 2026-11-01 | Tripo | okuma_tomohide（第 3 位） | 同上 | 25＋20＋0 | 24,985 | `dfa7ee32-fefd-455d-9f44-631342f47e2e`；`TripoV1/okuma_tomohide/` | 一次可用：9,345 tris、80 骨；黑具足、狼皮披肩 |
| 2026-11-01 | Tripo | sasaki_kojiro（第 4 位） | 同上 | 25＋20＋0 | 24,940 | `ec05329a-4a01-4979-ae03-977349866a5c`；`TripoV1/sasaki_kojiro（第/` | 一次可用：9,306 tris、80 骨；深藍羽織、長髮。綁骨進度條停住，重新整理頁面後綁骨已完成 |
| 2026-11-01 | Tripo | otani_yoshitsugu（第 5 位） | 同上 | 25＋20＋0 | 24,895 | `a660358f-342f-4e5e-bf98-afe4c9d7adc0`；`TripoV1/otani_yoshitsugu（第/` | 一次可用：9,766 tris、80 骨；藍頭巾、具足 |
| 2026-11-01 | Tripo | maeda_toshiie（第 6 位） | 同上 | 25＋20＋0 | 24,850 | `adcab301-d9af-4d27-92c2-02cbd6a9f8d3`；`TripoV1/maeda_toshiie（第/` | 一次可用：9,612 tris、80 骨；赤具足、長馬尾 |
| 2026-11-01 | Tripo | nohime（第 7 位） | 同上 | 25＋20＋0 | 24,805 | `6faec3a0-bbbc-4507-862a-2d8f0fa11301`；`TripoV1/nohime（第/` | 一次可用：9,551 tris、80 骨；紅色蝶紋打掛 |
| 2026-11-01 | Tripo | kojima_sadaoki（第 8 位） | 同上 | 25＋20＋0 | 24,760 | `749c3ffb-a8ad-456e-864e-294226dd85de`；`TripoV1/kojima_sadaoki（第/` | 一次可用：9,782 tris、80 骨；暗紅具足、背刀 |
| 2026-11-01 | Tripo | shimazu_yoshihiro（第 9 位） | 同上 | 25＋20＋0 | 24,715 | `8b0d037d-cf7f-4078-b5d9-c5d057438951`；`TripoV1/shimazu_yoshihiro（第/` | 一次可用：9,586 tris、80 骨；黑具足、背大錘 |
| 2026-11-01 | Tripo | maeda_keiji（第 10 位） | 同上 | 25＋20＋0 | 24,670 | `ccb5bcac-c4ac-48dd-96f8-8cc06394147a`；`TripoV1/maeda_keiji（第/` | 一次可用：9,431 tris、80 骨；橘色具足、紅髮、花紋披風 |
| 2026-11-01 | Grok Build CLI（image_gen） | 場景元件參考圖 7 張（崖壁直段、崖壁轉角、竹、闊葉樹、本陣泉水、商店、大將塔） | 1:1，三分之四俯角，「low-poly、形狀簡單、細節少」，背景鋪滿淺灰 | 不另計費 | — | scratchpad `grok/scene/<id>/`；`TripoStaticV1/<id>/reference/` | 7 張一次可用 |
| 2026-11-01 | Tripo（image-to-3D，單張圖，不綁骨） | cliff_straight | H3.1、2K、去光、PBR 關、三角面、面數上限 1,500；FBX 2K | 25 | 24,645 | `1b351cf9-1728-4066-8611-770ea7cc6f89`；`TripoStaticV1/cliff_straight/` | 1,360 tris。第一次匯出的貼圖名稱帶連字號（`low-poly_grassy…`），UE 匯入時被拒；匯出時把檔名改成 `cliff_straight` 重新匯出（0 點）後可用 |
| 2026-11-01 | Tripo | cliff_corner | 同上，上限 1,500 | 25 | 24,620 | `74867975-0e9a-4b1e-a937-f29e989dfd98` | 1,416 tris |
| 2026-11-01 | Tripo | bamboo_tree | 同上，上限 800 | 25 | 24,595 | `6dbda8c0-18fa-4dc9-b970-bbf9e1b71446` | 774 tris |
| 2026-11-01 | Tripo | broadleaf_tree | 同上，上限 800 | 25 | 24,570 | `2a72b4e4-3067-407d-bacd-d101ada03174` | 694 tris |
| 2026-11-01 | Tripo | general_tower（大將塔） | 同上，上限 5,000 | 25 | 24,545 | `86d5f473-253e-4fcc-b276-584b38272058` | 4,616 tris |
| 2026-11-01 | Tripo | fountain_honjin（本陣泉水） | 同上，上限 8,000 | 25 | 24,520 | `7967e9e8-898c-4f5b-b473-dde4b558180c` | 7,171 tris |
| 2026-11-01 | Tripo | shop_stall（商店） | 同上，上限 8,000 | 25 | 24,495 | `c2f679cc-aea9-49a1-babc-93178743d39a` | 7,313 tris |
| 2026-11-21 | Grok Build CLI（image_gen） | weapon_tanto（服部半藏等 tanto 類短刀）參考圖 1 張 | 1:1 橫放側視，握把在左、刀尖在右；藍繩白鮫皮柄、黑圓刀鐔，與 weapon_katana 同風格；淺灰單色背景 | 不另計費 | — | `TripoStaticV1/weapon_tanto/reference/weapon_tanto_front.png`（sha256 `cc54eee1…`） | 第一次有生成，但 Grok 存檔時用完回合數，沒有拿到檔案；第二次改成回傳圖檔路徑再自己複製，一次可用 |
| 2026-11-21 | Tripo（studio，巡檢操作） | weapon_tanto | image-to-3D 單張圖、H3.1、銳利幾何 on、AI 補全 off、紋理 2K、去光 on、PBR off、三角面上限 10,000、不綁骨、8K 關；匯出 FBX 2K 不扣點 | 40 | 11,785 | `41314bc7-fe16-48cd-b6fe-19bfe92a2c0c` | 9,528 面／6,570 頂點。依使用者「以一次可用為準、不硬選最便宜」選 H3.1。刀身截面幾乎是方棒（厚 0.054、寬 0.065），在 Blender 壓薄成刃朝 -Z 的楔形，存成衍生的 `weapon_tanto_thin`（0 點，manifest 記 derived_from）；Tripo 原檔留在 `weapon_tanto` |

7 位是先連續送出生成、再逐一綁骨，所以點數是交錯扣的，中間的剩餘點數不逐列記。7 位合計 315 點（7410 → 7095），與「7 × 45」相符。

參考圖目前放在 session scratchpad（`%USERPROFILE%\AppData\Local\Temp\claude\D--omoba\0d0543d3-d3f5-47ba-ad1a-fbfdc56e2338\scratchpad\tripo\grok\`），每位英雄採用的版本：saika a1；omatsu 正側 a1／背 a2；oichi 正背 a2／側 a1；inahime、tamako 全 a1；asai 正 a1／側背 a2；murakami 正背 a2／側 a1；date 正側 a2／背 a1。已複製進 `omfue/SourceArt/Characters/TripoV1/<hero_id>/reference/<hero_id>_<view>.png`，旁邊的 `.prompt.txt` 是最終版 prompt（a1 圖用的版本少了「背景滿版」與側面手臂兩句）。

### saika_magoichi 試點結果（2026-10-27）

- 點數：生成 25＋綁定 20＋匯出 0＝**45 點／英雄**（7455 → 7410）。其餘 7 位照同樣設定估 315 點。
- 匯入：61 骨、高 99.6 cm、2K basecolor 嵌入 FBX；UE auto characterization 直接認得 UE5 Mannequin 骨架（21 條 chain，不必手動指定），43 支動畫都直立。
- 尺寸由 runtime 依網格邊界正規化到英雄 120 world units，不必手調。
- 第一版 retarget 的手臂穿過身體（Tripo 朝 +Y，動畫庫朝 −Y，見 errors.md E122）。修正後重新 retarget，不需要重新生成，沒有花點數。
- 證據（修正後）：側面截圖 `.ai-collab/tripo-saika-sanity-1/idle_move_attack.png`；遊戲內 `.ai-collab/tripo-saika-sanity-1/ingame_far_camera.png`、影片 `target/spotlight-tripo-fixed/saika_magoichi/`。

### 8 位全部完成（2026-10-27）

- 總點數：8 × 45 = **360 點**（7455 → 7095）。每位一次就可用，沒有重生。
- 全部是 61 骨、約 100 cm。retarget 都自動做了 facing 180 修正，參考姿勢誤差 3–5°。`Om.Runtime.NativeHeroPoseSanity` 8/8 通過（omatsu 的 idle 改成 Idle_Loop 之後）。
- 證據：
  - 側面 idle／跑步／attack：`.ai-collab/tripo-pose-2/all_heroes_idle_move_attack.png`（每位的單張在 `.ai-collab/tripo-pose-2/<hero>/png/`）。
  - 8 人同框的 MOBA 鏡頭：`.ai-collab/tripo-pose-2/ingame_lineup_moba_camera.png`；影片在 `target/spotlight-lineup/saika_magoichi/`。

### 總結（2026-10-27 最終：英雄、三個非英雄階段與守衛完成後）

| 項目 | 資產 | Tripo 點數 |
|---|---|---|
| 英雄 | 8 位（生成＋綁骨） | 360 |
| 階段 1 建築 | 塔、主堡、抑制塔（只生成，不綁骨） | 75 |
| 階段 2 小兵 | 近戰兵、遠程兵、攻城兵 | 135 |
| 階段 3 野怪 | 河童、天狗、鬼 | 135 |
| 守衛 | 石燈籠（只生成，不綁骨） | 25 |
| **本工作合計** | 18 個模型，全部一次可用，沒有重生 | **730** |

- 帳號從 7455 降到 3230，少了 4225 點。其中 730 點是上表；其餘 3495 點（1500＋495＋1500）在階段之間被別處用掉，不是這項工作花的（見上表備註）。
- 陣營色與阿市的配色都在建置期上色，沒有花點數。Grok 是訂閱制，不另計費。
- 在 runtime 中的對應：
  - 英雄：每位使用自己的 Tripo 身體。
  - 建築（`TripoStaticV1`）有友方／敵方兩套變體。
  - 小兵有友方／敵方兩套變體。
  - 野怪不分陣營：天狗是一般營地與南北守衛，鬼是 epic，河童是營地小怪。
  - 視野守衛（moba_ward）是石燈籠，顏色依擁有者英雄的隊伍；原本是預設方塊（errors.md E151）。
- 尚未換成 Tripo 的：訓練用英雄（training_vanguard、training_luminary）仍是 CC0 模型；它們現在是 test-only，正式對局不會出現。TD 與訓練模式的 30 個類別仍沒有模型，不在 build 期「單位不可沒有模型」檢查的範圍內。

## Mixamo 動作

來源都是 mixamo.com（Adobe，帳號 damody），不花點數。下載設定：FBX Binary、Without Skin、30fps、Keyframe Reduction none。原始檔在 `target/mixamo-input/`（不進版控）；轉到動畫庫骨架後，由 `scripts/mixamo_clips.lua` 產生 `omfue/Content/Omoba/Characters/AddedClipsV1/`。Mixamo 的授權條款尚未在網站上逐條確認，記在下方「待決定」。

| 日期 | Mixamo 動作（檔名） | 卡片說明 | clip | 用途 |
|---|---|---|---|---|
| 2026-11-02 | T-Pose | 轉骨架用的基準姿勢 | — | `mixamo_to_library.py` 的參考 |
| 2026-11-02 | Great Sword Slash | Great Sword Slash 系列（C 下載） | Mx_Sword_Slash | 刀 |
| 2026-11-02 | Stable Sword Inward Slash | Inward Slashing With A Sword Standing Stable | Mx_Sword_Inward | 刀普攻 |
| 2026-11-02 | Stable Sword Outward Slash | Outward Slashing With A Sword Standing Stable | Mx_Sword_Outward | 刀普攻、暴擊 |
| 2026-11-02 | Withdrawing Sword | 拔刀（C 下載） | Mx_Sword_Draw | 居合 |
| 2026-11-02 | Standing Melee Attack Downward | Downward Attack With Axe | Mx_Axe_Down | 斧下劈 |
| 2026-11-02 | Standing Melee Attack Horizontal | Right To Left Attack With Axe | Mx_Sweep | 斧、槍橫掃 |
| 2026-11-02 | Great Sword Slash（存為 Great Sword Downward Slash） | Great Sword Downward Slash | Mx_Axe_Smash | 砸地 |
| 2026-11-02 | Bayonet Stab | Advancing And Stabbing With Rifle Bayonet Or Spear | Mx_Spear_Thrust | 槍突刺（轉 39 度、手腕傾 50 度）|
| 2026-11-02 | Thrust Slash | Thrust And Slash With Blade | — | 試過沒有採用：接觸時槍身是豎的 |
| 2026-11-02 | Upward Thrust | Upward Weapon Thrust | Mx_Spear_Upward | 槍上挑 |
| 2026-11-02 | Firing Rifle | Firing A Rifle While Standing | Mx_Rifle_Fire | 鐵砲射擊 |
| 2026-11-02 | Standing Taunt Battlecry | Battlecry With Axe | Mx_Battlecry | 吶喊、Buff |
| 2026-11-02 | Charge | Pointing Onward Charge | Mx_Charge | 衝鋒起手（只取前 100 幀） |
| 2026-11-02 | Standing Melee Attack Kick Ver. 1 | Kick With Right Foot Holding Axe | Mx_Kick | 踢 |
| 2026-11-02 | Throw | Throwing An Object From A Standard Pose | Mx_Throw | 投擲 |
| 2026-11-02 | Two Hand Spell Casting | Casting A Spell With Two Hands | Mx_Cast_Two | 雙手施法（只取前 75 幀） |
| 2026-11-02 | Standing 2H Magic Attack 03 | Two Handed Casting Spell Forwards Sustained | Mx_Channel | 引導（只取前 90 幀） |
| 2026-11-02 | Standing React Death Backward | Death Falling Backwards | Mx_Death_Back | 第二種死亡 |

## 特效模型（10 位演示英雄，預算 3,000 點）

使用者 2026-11-02 給 3,000 點，為這 10 位的技能特效建模；累計到 2,700 回報 main，到 3,000 停止。累計以這張表為準，不用帳號餘額的差額（帳號有其他人或其他工作在用）。

- 開工前帳號餘額（2026-11-03 02:40，帳號畫面）：**24,355 點**。
- 設定：單張圖、不綁骨、去光、PBR 關、三角面；小件面數上限 1,500，單件不超過 5,000；靜態網格。

| 日期 | 工具 | 模型 | 用途（招式） | 點數 | 累計 | 帳號餘額 | 任務 ID | 結果 |
|---|---|---|---|---|---|---|---|---|
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_war_hammer | 島津 R 不動戰錘（c03t_hammer） | 25 | 25 | 24330 | `f1995d71-040b-4603-afde-4c7e0a78a3f2` | 1,399 tris；試點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_swallow | sasaki W（c22e_swallow） | 25 | 50 | 24305 | `b8e175c9-7bb0-4add-a799-1a10ad39b583` | 1406 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_rock_chunk | yamagata Q（b20w_rock） | 25 | 75 | 24280 | `da5db5e9-0dc7-4908-8a1e-e53cb794f499` | 1414 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_throw_axe | kojima W（b27e_axe） | 25 | 100 | 24255 | `2a3a479b-b146-4ae4-9009-1b4d6da3cd66` | 1374 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_fire_bomb | nohime R（a26t_bomb） | 25 | 125 | 24230 | `3f56f2c1-e1a3-4772-a79c-1d729c9a6275` | 1412 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_cannon_shell | nohime Q（a26w_flak） | 25 | 150 | 24205 | `5249e1aa-c1a2-416f-8d4d-a505a9a3bc1e` | 1430 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_rocket | nohime W（a26e_rocket） | 25 | 175 | 24180 | `f5780828-c790-4759-a9a6-033280e8a5aa` | 1350 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_arcane_arrow | otani C（a12f_arrow） | 25 | 200 | 24155 | `5f69627b-1e4d-4fa7-91b0-0497484d9a4a` | 1332 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_fissure_blade | kojima R（b27t_slam） | 25 | 225 | 24130 | `090d2df0-72e2-4b25-998e-d80558ab1cd6` | 1410 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_earth_crown | yamagata W（b20e_thunderclap） | 25 | 250 | 24105 | `d2e51e27-74b8-43fd-9a94-485908138f39` | 1378 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_thunder_spear | keiji W（c05e_bolt） | 25 | 275 | 24080 | `ec2d9c19-a40f-4f7c-ae81-50dbe385acd4` | 1416 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_fire_wings | okuma R（b26t_wings） | 25 | 300 | 24055 | `50913490-8d72-41e8-926c-7e5231d92828` | 1500 上限 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_shock_dome | okuma Q（b26w_shockwave） | 25 | 325 | 24030 | `41a17c6c-f481-471b-a9e8-1fc8cca7ef36` | 1500 上限 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_thunder_sword | tokugawa E（a01r_lightning） | 25 | 350 | 24005 | `08956e34-7f8c-435f-99d9-7f0306edadf3` | 1500 上限 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_war_banner | tokugawa R（a01t_vo） | 25 | 375 | 23980 | `1f48d21b-7d2d-48f7-ad1c-bbfd43a83a05` | 1388 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_spear_head | toshiie Q（a14w_spear_cast） | 25 | 400 | 23955 | `9ebeb1a1-6fe3-4ec3-b802-dd273889ce3d` | 1208 面，靜態，匯出 FBX 0 點 |
| 2026-11-03 | Tripo（單張圖、H3.1、512） | fx_iron_bell | shimazu Q（c03w_vo） | 25 | 425 | 23930 | `46852dae-614d-4b69-a129-6a07e144e8fa` | 1347 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_rope_net | tokugawa W（a01e_net_land） | 25 | 450 | 20535 | `8ad243fc-ba0f-4366-96e0-79c316bd474f` | 1470 面的網格撐不起網孔，成品是破碎實心片，未採用 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_tower_shield | kojima E（b27r_model_grow） | 25 | 475 | 20510 | `52335c43-fda4-482c-805d-4779d3979b43` | 1340 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_oni_mask | okuma W（b26e_voice） | 25 | 500 | 20485 | `d3f409a8-b015-4908-8056-583c40558ce3` | 1396 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_wind_spiral | keiji Q（c05w_vo） | 25 | 525 | 20460 | `b33e71c4-378a-4d49-9cf8-73210438f29c` | 1416 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_fury_spear | toshiie R（a14t_title） | 25 | 550 | 20435 | `f1a19e3c-bb68-4e00-b4e9-dd931a0fc3f6` | 1500 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | weapon_flintlock | 濃姬雙手槍（左右共用） | 25 | 575 | 20410 | `a67be971-fe4f-4a43-ade1-270c8f4d8d9f` | 1460 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_earth_spikes | yamagata W（試做） | 25 | 600 | 20115 | `c3e306dd-0d81-4eba-9b32-a36b8d820897` | 1374 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_powder_keg | nohime W（試做） | 25 | 625 | 20090 | `b1d27aa3-bbb1-474a-8b27-ded6673255e0` | 1393 面，靜態，匯出 FBX 0 點 |
| 2026-11-04 | Tripo（單張圖、H3.1、512） | fx_stone_shards | kojima W（試做） | 25 | 650 | 20065 | `793b922e-0903-4c9c-b7c5-a70e5ac7e246` | 1408 面，靜態，匯出 FBX 0 點 |

2026-11-04 帳號使用記錄另有文字生成模型：14:54～14:57 約 9 筆（每筆 30 點，共 270；3 筆由資產時間推得）與 22:17 一筆 30 點。線 C 只用單圖生成，這些標為非本工作線，不計入上表累計。
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_medicine_inro | tokugawa Q（試做） | 25 | 675 | 20010 | `efbcb0d3-69b4-4162-9229-c50acc91b14e` | 1392 面，靜態，匯出 FBX 0 點 |
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_armor_plate | yamagata E（試做） | 25 | 700 | 19985 | `d2540e3c-6e34-4c64-bfdf-349df6a10089` | 1314 面，靜態，匯出 FBX 0 點 |
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_giant_nodachi | sasaki X（試做） | 25 | 725 | 19960 | `61ebe360-cb86-4e5b-8d96-34c122b54956` | 1392 面，靜態，匯出 FBX 0 點 |
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_oozutsu_cannon | nohime R（試做） | 25 | 750 | 19935 | `d02fb00f-0e8b-480d-acb1-1c5e94fa7302` | 1418 面，靜態，匯出 FBX 0 點 |
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_gunbai_fan | otani X（試做） | 25 | 775 | 19790 | `5f2246f3-3eaf-4a50-8aae-b6e9858f5dd5` | 1408 面，靜態，匯出 FBX 0 點；餘額取自頁面（生成前 19815，帳本上一列 19935，差 120 點非本線帳目） |
| 2026-11-05 | Tripo（單張圖、H3.1、512） | fx_gunsen_fan | otani X（試做） | 25 | 800 | 19765 | `c6ce0a11-3958-4f35-8cf3-9e57f757cf5e` | 1215 面，靜態，匯出 FBX 0 點；開合軍扇，取代圖釘版軍配（圖釘版模型保留未用）；餘額取自頁面 |

### 全部英雄第一版（2026-11-06 起）

使用者 2026-11-06 指示先把全部英雄做完。每位單張正面圖（Grok）、H3.1、2K、去光、PBR 關、三角面、上限 10,000；人形綁骨 UE5 Mannequin；FBX Mixamo 2K。生成 25＋綁定 20＋匯出 0。不計入特效模型的 3,000 點。開工前帳號餘額 19,645。

對帳：「綁骨後帳號餘額」是當時畫面上的數字。兩個分頁同時生成、綁骨，加上畫面顯示會落後實際扣點，所以單一列的數字不一定剛好比前一列少 45。合計為準。77 位 × 45 = 3,465，加上 ishida_mitsunari 多扣 20，共 3,485。多扣原因：第一次綁骨誤用 Mixamo 骨架，按「重試」改用 UE5 Mannequin 重綁，所以這位實際花 65。19,645 − 3,485 = 16,160，與 2026-11-06 06:52 畫面餘額相符，沒有其他多扣。

| 日期 | 英雄 | 點數 | 綁骨後帳號餘額 | 任務 ID | 結果 |
|---|---|---|---|---|---|
| 2026-11-06 | tachibana_ginchiyo | 45 | 19600 | `f9223c37-0e2c-4026-9682-be8d13de05ae` | 9723 面，80 骨 |
| 2026-11-06 | inaba_ittetsu | 45 | 19555 | `cdaf5630-3298-45ef-81a9-2b013b903485` | 9650 面，80 骨 |
| 2026-11-06 | kakizaki_kageie | 45 | 19510 | `a0161288-1d61-4095-b2cc-eee9338572c5` | 9773 面，80 骨 |
| 2026-11-06 | torii_mototada | 45 | 19465 | `4461cf19-dcbb-4bd6-8f54-ac63363783de` | 9456 面，80 骨 |
| 2026-11-06 | sakuma_morimasa | 45 | 19420 | `d65bb710-9e46-495d-8116-31c01bcfd15d` | 9316 面，80 骨 |
| 2026-11-06 | akechi_mitsuhide | 45 | 19375 | `7f5d959f-c844-4542-9a1c-bec6fdda8fea` | 9126 面，80 骨 |
| 2026-11-06 | ukita_hideie | 45 | 19330 | `fa821ee3-e45b-4014-9a0d-4b1aaabf2da6` | 9486 面，80 骨 |
| 2026-11-06 | shima_sakon | 45 | 19285 | `e6726205-9888-4835-98a8-14a0ab6afc66` | 9334 面，80 骨 |
| 2026-11-06 | saito_yoshitatsu | 45 | 19240 | `fcbcab07-5e78-4331-8eb8-c90a8705c92d` | 9308 面，80 骨 |
| 2026-11-06 | yagyu_muneyoshi | 45 | 19195 | `ea91a755-21f6-4acc-b0ae-e9b355c1f2b6` | 9348 面，80 骨 |
| 2026-11-06 | kuroda_yoshitaka | 45 | 19150 | `3f5b4bfa-ea93-4c05-acbc-b0d50f8d7ae7` | 9864 面，80 骨 |
| 2026-11-06 | saito_dosan | 45 | 19105 | `631ce852-43c1-4960-87bf-d3321cb44991` | 9445 面，80 骨 |
| 2026-11-06 | sengoku_hidehisa | 45 | 19060 | `56e80546-d916-4975-aba4-6bfd240aa4f6` | 9884 面，80 骨 |
| 2026-11-06 | niwa_nagahide | 45 | 19015 | `c57262bd-ccf1-49ff-8746-235a4303e49f` | 9775 面，80 骨 |
| 2026-11-06 | maeno_nagayasu | 45 | 18970 | `241d31fb-90e6-4b09-830b-0525da2bda01` | 9813 面，80 骨 |
| 2026-11-06 | takeda_katsuyori | 45 | 18925 | `1c70cbb4-52d9-4aaa-a648-e03e65082497` | 9668 面，80 骨 |
| 2026-11-06 | fuma_kotaro | 45 | 18880 | `721a65b0-5e8d-4d1b-b59a-0db00a465942` | 9394 面，80 骨 |
| 2026-11-06 | akechi_hidemitsu | 45 | 18835 | `1b5c1049-6144-464f-8579-d97a2ae39e71` | 9794 面，80 骨 |
| 2026-11-06 | honda_masanobu | 45 | 18790 | `66bfc035-e61a-4b90-aad6-774f759db173` | 9764 面，80 骨 |
| 2026-11-06 | saito_tomonobu | 45 | 18745 | `7195ac3a-638b-44f5-94cc-48b66387f38e` | 9859 面，80 骨 |
| 2026-11-06 | mori_motonari | 45 | 18700 | `256b8e8d-c30a-466c-a39f-6aae10f6c34f` | 9356 面，80 骨 |
| 2026-11-06 | kikuhime | 45 | 18655 | `f69bf1b0-eae7-4fc2-899a-1b872e48eda5` | 9408 面，80 骨 |
| 2026-11-06 | sanada_masayuki | 45 | 18610 | `26f1de40-fe9c-4745-9e74-4134cd6e89da` | 9786 面，80 骨 |
| 2026-11-06 | koihime | 45 | 18565 | `9d28d128-bf29-48a6-a60f-6d5170b7a621` | 9227 面，80 骨 |
| 2026-11-06 | takeda_shingen | 45 | 18520 | `40a492d4-39de-4b39-a0fb-4dea6ab35760` | 9570 面，80 骨 |
| 2026-11-06 | kuki_yoshitaka | 45 | 18450 | `670ab020-adf2-4e14-ac6a-f02da00f47d9` | 9841 面，80 骨 |
| 2026-11-06 | ishikawa_kazumasa | 45 | 18405 | `347449e6-4b5b-487a-af3f-dd100b43acc8` | 9738 面，80 骨 |
| 2026-11-06 | kamiizumi_nobutsuna | 45 | 18385 | `ab218971-e062-4148-9669-ee5c78c021e0` | 9446 面，80 骨 |
| 2026-11-06 | chosokabe_motochika | 45 | 18340 | `c469ee7b-53dd-4f44-9f65-2a5946c255ae` | 9230 面，80 骨 |
| 2026-11-06 | honganji_kennyo | 45 | 18295 | `85b6423e-1e06-4ae9-86cb-4338b336adec` | 9806 面，80 骨 |
| 2026-11-06 | naoe_kanetsugu | 45 | 18250 | `29a90fb9-d455-46ae-a12f-994979e93afa` | 9794 面，80 骨 |
| 2026-11-06 | otomo_sorin | 45 | 18205 | `b48e5edb-9532-404e-9a99-68e62b2fcf05` | 9310 面，80 骨 |
| 2026-11-06 | takenaka_shigeharu | 45 | 18160 | `c8cbf092-f875-4fba-892b-194a62218ffc` | 9520 面，80 骨 |
| 2026-11-06 | baba_nobufusa | 45 | 18115 | `d640d4ab-db5f-44f3-8fcc-1ab200fee65b` | 9236 面，80 骨 |
| 2026-11-06 | sassa_narimasa | 45 | 18070 | `24f30d9d-aad8-42b9-a19f-3d82e12b3169` | 9965 面，80 骨 |
| 2026-11-06 | miyoshi_nagayoshi | 45 | 18025 | `51c6b90a-de5a-4ec9-8c1b-82006c5b576c` | 9370 面，80 骨 |
| 2026-11-06 | usami_sadamitsu | 45 | 17980 | `b8217449-f960-4a04-899a-b14470f87144` | 9550 面，80 骨 |
| 2026-11-06 | tachibana_muneshige | 45 | 17910 | `f1aaaf81-a359-4001-ac07-b11a8dbc0ff7` | 9700 面，80 骨 |
| 2026-11-06 | kashin_koji | 45 | 17890 | `cecb810f-e97a-4c4b-987c-4f2e5149f3fe` | 9481 面，80 骨 |
| 2026-11-06 | shibata_katsuie | 45 | 17820 | `792cb90c-e92c-4cc1-874a-fb99cb2674f4` | 9463 面，80 骨 |
| 2026-11-06 | hirate_masahide | 45 | 17800 | `b5c6c3e2-472f-4a4f-bf44-84c27439c601` | 9432 面，80 骨 |
| 2026-11-06 | oda_nobunaga | 45 | 17730 | `0b72fb63-abe1-4cc4-85e2-9cb5faffb4f8` | 9416 面，80 骨 |
| 2026-11-06 | ishida_mitsunari | 45 | 17690 | `f98de3f6-ebb0-4a88-8fc2-49ec9d0c58e4` | 9412 面，80 骨 |
| 2026-11-06 | uesugi_kenshin | 45 | 17645 | `68b72a42-c119-409c-b42f-4de9c3489653` | 9534 面，80 骨 |
| 2026-11-06 | mori_ranmaru | 45 | 17600 | `36fb733d-f568-4c8f-aeaf-b42306c4e45b` | 9434 面，80 骨 |
| 2026-11-06 | izumo_no_okuni | 45 | 17550 | `40df8c7f-7c3b-4365-8bbd-4d3ff642b320` | 9926 面，80 骨 |
| 2026-11-06 | takigawa_kazumasu | 45 | 17510 | `aa067c60-83b2-4bb5-87c5-0cebc4dfb329` | 9610 面，80 骨 |
| 2026-11-06 | kirigakure_saizo | 45 | 17460 | `3663fdcd-c8de-4592-9904-669a2d7b5bbb` | 9480 面，80 骨 |
| 2026-11-06 | ryuzoji_takanobu | 45 | 17420 | `16f76795-7444-4caf-8d56-735d522eb55c` | 9762 面，80 骨 |
| 2026-11-06 | sakai_tadatsugu | 45 | 17370 | `501af536-ddcb-4d1c-9fea-2cb594acd45d` | 9434 面，80 骨 |
| 2026-11-06 | sakakibara_yasumasa | 45 | 17330 | `9323a9b4-2c53-4ebb-b796-e4ee47a79809` | 9413 面，80 骨 |
| 2026-11-06 | miyamoto_musashi | 45 | 17280 | `4071b75a-1fb3-4ae6-8e0a-f383fb821023` | 9276 面，80 骨 |
| 2026-11-06 | ii_naomasa | 45 | 17240 | `4e98744f-da1d-4588-a866-40f256baeb11` | 9746 面，80 骨 |
| 2026-11-06 | nene | 45 | 17190 | `9e6804f6-fcff-49e6-857b-6cbd90299e1f` | 9479 面，80 骨 |
| 2026-11-06 | yamamoto_kansuke | 45 | 17150 | `ef3a6d70-548b-47e7-8321-a19bea23baea` | 9620 面，80 骨 |
| 2026-11-06 | matsuhime | 45 | 17100 | `baeff518-8c52-4131-9379-8abffe351ac4` | 9642 面，80 骨 |
| 2026-11-06 | kato_kiyomasa | 45 | 17060 | `b3876e8f-63f4-4cc4-ba62-2339ef9d3943` | 9741 面，80 骨 |
| 2026-11-06 | katakura_kagetsuna | 45 | 17010 | `429eeaa8-f2bc-4036-9552-acb1b5dbe96b` | 9807 面，80 骨 |
| 2026-11-06 | ise_hime | 45 | 16970 | `74bde15f-d33c-4527-b2b8-a29c70a5038b` | 9386 面，80 骨 |
| 2026-11-06 | kosokabe_chikayasu | 45 | 16920 | `b698ed98-280d-4994-8926-1823c6ff692a` | 9820 面，80 骨 |
| 2026-11-06 | chacha | 45 | 16880 | `9d099ed8-96f2-4362-9589-ff1686487e8c` | 9637 面，80 骨 |
| 2026-11-06 | hashiba_hideyoshi | 45 | 16830 | `557999bd-24f4-4e61-b6a9-e2c9d16ec741` | 9617 面，80 骨 |
| 2026-11-06 | mogami_yoshihime | 45 | 16790 | `d991ec9b-86ea-4577-b7e6-31a04a9263a5` | 9682 面，80 骨 |
| 2026-11-06 | zuiryuin_nisshu | 45 | 16740 | `f295ab67-7daf-4019-9f63-592a863eb2cc` | 9506 面，80 骨 |
| 2026-11-06 | momochi_sandayu | 45 | 16700 | `4b5f9b8e-7edc-414a-a1a8-7aa215dc07af` | 9776 面，80 骨 |
| 2026-11-06 | hachisuka_masakatsu | 45 | 16650 | `ac947084-0e44-4bc2-bf33-4e5daf35534b` | 9590 面，80 骨 |
| 2026-11-06 | imagawa_yoshimoto | 45 | 16610 | `5d75fc57-8e1b-4309-865d-270e76ed40c7` | 9279 面，80 骨 |
| 2026-11-06 | matsunaga_hisahide | 45 | 16560 | `2e511dfd-600c-4c90-a263-1aa1c2a285be` | 9723 面，80 骨 |
| 2026-11-06 | tachibana_dosetsu | 45 | 16520 | `4afd79dd-d0fe-44f9-93e4-d0502848fdf8` | 9552 面，80 骨 |
| 2026-11-06 | hattori_hanzo | 45 | 16470 | `ee16b1b5-29bc-4e61-9ab3-06814f537c89` | 9486 面，80 骨 |
| 2026-11-06 | ashikaga_yoshiaki | 45 | 16430 | `5804a202-1649-4cd1-aa2c-5acabb7f9bd1` | 9539 面，80 骨 |
| 2026-11-06 | mochizuki_chiyome | 45 | 16380 | `1ab539e8-d16e-46af-8bfb-ff78170f8f16` | 9606 面，80 骨 |
| 2026-11-06 | kato_danzo | 45 | 16340 | `4ff8fdb3-dc7e-4331-955f-91206ef7e78b` | 9730 面，80 骨 |
| 2026-11-06 | kobayakawa_takakage | 45 | 16290 | `46ea4051-bb0f-416d-91c5-dd5d37deb4ef` | 9459 面，80 骨 |
| 2026-11-06 | akiyama_nobutomo | 45 | 16250 | `25fa5faf-b809-4584-8936-23ca3451126e` | 9980 面，80 骨 |
| 2026-11-06 | taigen_sessai | 45 | 16200 | `2dff4b7a-344c-455b-be26-a259f880bef3` | 9456 面，80 骨 |
| 2026-11-06 | ishikawa_goemon | 45 | 16160 | `8aa92fbd-2d20-40eb-8561-262230689556` | 9279 面，80 骨 |

## 地圖物件試做（nobu 美術打磨，2026-12-23）

帳號餘額 18,330 → 17,890，共 440 點；沒有買點數；同日第二輪見下表。每件 110 點＝智慧網格 P2.0 四邊面 100＋2K 貼圖 10（選 8K 時是 30）。匯出 0 點。參考圖用 Tripo 生圖（Nano Banana），每次按鈕標價 0（原價 20，帳號有免費次數 1000）。模型設為私有，去光關閉，保留手繪明暗。

| 模型 | 任務 | 填面數 | 得到的四邊面 | 花費 |
|---|---|---|---|---|
| pine_tree（松樹） | `65ffc1e3-3b3a-4beb-888c-7da667580c6c` | 750 | 845 | 110 |
| camp_fence（營地柵欄） | `d7b1b648-ef69-4b3f-9ed4-e7a45a342bbf` | 500 | 599 | 110 |
| war_banner（軍旗） | `a6d4c274-55cc-440d-ace5-4c3bb0914cab` | 500 | 596 | 110 |
| grass_clump（草叢） | `23ebdd2f-dd61-4d06-ac09-9aa5ab88d299` | 500 | 259 | 110 |

智慧網格的面數下限是 500（四邊面、三角面都一樣），比 500 更低要在匯入後減面。

## 待決定

- Mixamo 動作的授權條款：一般理解是可用於遊戲，但還沒在網站上逐條確認。
- FlowHMR 影片動作捕捉（2026-11-09，`docs/character_pipeline/flowhmr-mocap.md`）：FlowHMR 權重、SMPL-H、VGGT-Omega 都只限非商業用途。商業發行前要取得授權或改用其他動作來源。
- 下載的 Tripo 原始模型（FBX／GLB）是否進版控。角色放在 `omfue/SourceArt/Characters/TripoV1/<id>/`，建築放在 `omfue/SourceArt/Structures/TripoStaticV1/<id>/`，都還沒 commit。`omfue/` 照使用者要求不納入一般 commit。
- Tripo 生成物的授權（免費方案是否可商用）。網站上沒有看到相關條款，仍待確認。
- Tripo 的「模型私密性」維持網站預設「仅分享」，18 個模型都在帳號的資產列表裡。要不要改成私密，屬於帳號設定，由使用者決定。
- 帳號點數在階段之間共少了 3495 點，原因不明。最後一次在資產列表看到不是這項工作做的家具模型，表示有其他人或其他工作在用同一個帳號，需要使用者確認。
- 原始下載（`%USERPROFILE%\Downloads\<id>.zip`，18 個）沒有刪除。收件用的解壓副本在本 session 的 scratchpad `tripo-dl/<hero>/`，保留期限不保證；已收件的 FBX 和 manifest（含下載檔的 sha256）在 `TripoV1/<hero>/`。
- 8 張 Grok 側面參考圖都沒有用在 Tripo 生成：多視角只上傳正＋背，因為 Grok 側面圖的手臂和武器位置常和正背不一致。

第二輪（同日，試做上限 1,000 點）：餘額 17,890 → 17,500，三件各 130 點；12-23 下載並匯入（下載 0 點），三角面為松 1,246（刪掉生成時多出的灰色尖片）、杉 934、楓 961。貼圖按鈕直接用預設解析度，每件 30 點而不是 10 點。試做累計 830 點。

| 模型 | 任務 | 得到的四邊面 | 花費 |
|---|---|---|---|
| pine_tree 重生 | `d968c266-eb50-4b20-85b2-43ca98516bf3` | 829 | 130 |
| cedar_tree（杉） | `325521c9-9030-44d1-8392-3132f40002f8` | 621 | 130 |
| maple_tree（楓） | `69f17fbe-22ef-4fac-af40-2ead470bd24f` | 685 | 130 |

第三階段（2026-12-24，整張地圖上限 3,000 點）：餘額 17,500 → 15,630，17 件各 110 點（智慧網格 100＋2K 貼圖 10），共 1,870 點，沒有重生。整張地圖累計 2,700 點。匯出 0 點，參考圖 0 點。

| 模型 | 任務 |
|---|---|
| river_rock | `dc6b8f9f-4270-477e-a88c-c21517ee5bb3` |
| stone_pillar | `911c6646-3ce8-4f9a-80b3-71f5f91a586b` |
| cattail | `9aaf9a10-7fee-47ca-82a4-ae22258b9ceb` |
| coin_pile | `aa157a8e-3c0f-4810-86cf-f91f6626e48c` |
| bone_pile | `656109f1-3777-4f1b-a4b7-ac9c244be299` |
| camp_fire | `768ad95f-cc87-4e95-96dc-5a01f14420f4` |
| fire_basket | `0ae16e49-b7f0-4f36-98a0-d384e87ca612` |
| sake_barrel | `b0777ad4-0fee-4642-a81c-e2909da86799` |
| camp_tent | `a4052a61-0511-4e14-9ab9-607f590f95bc` |
| weapon_rack | `ec09fbf0-66c1-47ba-9aea-d6a3a37e4f24` |
| turtle | `2e558462-08b7-462b-8740-5b900a57b47a` |
| treasure_chest | `f5fd8671-8389-4e3e-9fcc-8aab655a391f` |
| wood_bridge | `de2f3f9f-5115-4194-90a3-5c2f17ed66c3` |
| wood_boat | `d7c4e687-8103-416e-b7d2-4918f5236f24` |
| giant_clam | `61c5bf5a-bed6-40ba-b537-a678725f72c4` |
| war_ship | `258cc43d-5595-4c32-97c4-d87d34d7b6cf` |
| shop_table | `15a52262-0ee9-4903-8797-821773f50010` |

收尾（2026-12-24）：餘額 15,630 → 15,400，共 230 點，沒有買點數。整張地圖累計 2,930 點。

| 模型 | 任務 | 花費 |
|---|---|---|
| bamboo_tree 重做 | `4f936cb3-2fd6-42b1-816e-b4fa73643473` | 110 |
| maple_tree 重生 | `8fbbb71b-a93e-4da7-b5b1-278f120344f8` | 120（貼圖兩次） |

建築試做（2026-12-24，整張地圖上限改為 3,400 點）：餘額 15,400 → 15,180，兩件各 110 點（智慧網格 100＋2K 貼圖 10），沒有重生。整張地圖累計 3,150 點。

| 模型 | 任務 | 三角面 |
|---|---|---|
| tower_sengoku（防禦塔） | `ede867f7-b302-4cd8-b7ac-2d8af94c7c74` | 5,309（原生成 5,133） |
| barracks_sengoku（兵營） | `3ee3eb8a-66b6-4945-9bb5-ee11fbc7e928` | 5,619（原生成 5,539） |

其餘四件（2026-12-24 23:41 起，由協調者轉達同意，使用者未在該對話親自回覆）：各 110 點，沒有重生。整張地圖累計 3,590 點，超過 3,400 上限 190 點。

| 模型 | 任務 | 三角面 |
|---|---|---|
| castle_sengoku（主堡） | `68405679-3298-45f1-a7f9-767d57ac3728` | 5,769 |
| general_sengoku（大將塔） | `ac70d1fb-6510-4282-9361-6807ce53c904` | 5,489 |
| spring_sengoku（泉水） | `fd31781a-bdb2-46bc-91fe-8fadc758d77a` | 4,847 |
| shop_sengoku（商店） | `f0a58361-7409-4cf4-b5f8-a13bf06a81a8` | 5,600 |

英雄武器（2026-12-25，W1，使用者當天選定做法並指定用自己的 Chrome）：餘額 12,885 → 12,785，四件各 25 點（H3.0、2K、去光、三角面 10,000），沒有重生：weapon_kanabo `226e0970`、weapon_kiseru `104ec52a`、weapon_shakujo `8a60364b`、weapon_snake_staff `8ffcbe20`。參考圖用 Grok 6 張（錫杖、蛇頭木杖各重畫一次），不計點。weapon_naginata 用現有模型拼接，0 點。

變身與召喚物（2026-12-25，W1 代 W6 生成，協調者轉達使用者同意）：五件共 205 點（四個人形各 25＋綁骨 20，狼 25），沒有重生：kuki_sea_beast `b3834186`、saito_fire_dragon `03215636`、summon_treant `668d5394`、summon_skeleton `6edf3110`、spirit_wolf `61e5aeb8`。結束時餘額 12,480；同時段 17:17～17:18 帳號裡另有四件武器（木弓、長槍、刀兩把，約 100 點）不是 W1 生成的。

召喚物第二批（2026-12-25 18:09～18:18，W1 代 W6 生成；使用者選「19 種都做新模型」、上限 850 點，協調者核准八個）：餘額 12,030 → 11,790，共 240 點，沒有重生：summon_cavalry `915349a2`、summon_fire_god `da981df8`（各 25＋綁骨 20）、summon_phoenix `718fbc14`、summon_tentacle `430e6f5d`、summon_beetle `7872a421`、summon_deer `c47e9338`、summon_spider `0156cc61`、fx_giant_shuriken `955fdfa9`（各 25）。參考圖用 Grok 10 張（鳳凰重畫兩次），不計點。

新野怪前三個（2026-12-25 19:16～19:31，W1 生成；使用者 12-25 同意需要的就生成、帳號留 5,000 點，協調者核准清單）：餘額 11,790 → 11,655，共 135 點，沒有重生：boss_cursed_warrior `257cc95f`、boss_bandit_king `177de300`、jungle_ninja `fba05294`（各 25＋綁骨 20）。參考圖用 Grok 畫，提示詞在各模型的 `reference/`。綁骨服務第一輪回錯誤 12003，沒有扣點，重試後成功。

新野怪與第一批其餘（2026-12-25 21:41～22:02，W1 生成；使用者 12-25 同意需要的就生成、帳號留 5,000 點，協調者核准清單）：餘額 11,655 → 11,230，共 425 點，沒有重生：jungle_ronin `4faae4a0`、jungle_bandit `0ccbe1de`、jungle_executioner `716065d0`、jungle_pirate `b6afcb02`、minion_teppo `6484f9f7`（各 25＋綁骨 20）、jungle_bear `840deab3`、courier_packhorse `f0b89e24`、weapon_keiji_spear `264bb7a8`、weapon_feather_fan `4cfa75df`、fx_arrow `44d11825`、fx_kunai `cd16bcf8`、summon_frog `cd717b74`、summon_vulture `df2f5344`（各 25）。參考圖用 Grok 畫，提示詞在各模型的 `reference/`。

第二批（2026-12-25 22:08～22:45，W1 生成；使用者 12-25 同意需要的就生成、帳號留 5,000 點，協調者核准清單）：餘額 11,230 → 10,485，共 745 點，25 個各一次，沒有重生：minion_samurai `ac94fa58`、jungle_strategist `b72297f7`、jungle_kabukimono `ce594d28`、jungle_pirate_captain `4d27732c`、summon_water_spirit `c23d60d6`、npc_merchant `d27ae406`（各 25＋綁骨 20）、fx_stone_wall `993bfe71`、summon_killing_stone `659432b9`、prop_jinmaku `c99299b0`、prop_rice_bales `b2939d03`、prop_war_drum `ea28f2d3`、tree_sakura `328fd9d1`、prop_hokora `98658a6f`、prop_jizo `bba00834`、prop_battle_debris `849362d8`、prop_farmhouse `4215270c`、prop_waterwheel `04bed96e`、river_rock_b `243c56f1`、gold_bag `b6f291a1`、prop_scroll `2ed3e5a7`、prop_hiragumo `feb48784`、fx_ice_spear `58fcc25b`、fx_volcano `657c07ea`、fx_dragon_head `0f69346d`、fx_demon_hand `c31c49ca`（各 25）。錢袋的參考圖重畫過，把西洋人頭金幣改成小判。綁骨時軍師、水式神、商人被判「不適合」，重試或選「仍要綁骨」後成功，沒有多扣點。
