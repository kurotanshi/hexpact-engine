# 製作主題包

[回到引擎文件](ENGINE.md)

## 先跑通一個主題

從專案根目錄操作。想從空目錄開始，請依 [README 的港灣演習範例](../README.md#製作主題包) 建立 `pack.json` 和 `terms.json`。想同時查看數值、選職與劇情，可在尚未建立 `themes/extended` 時複製測試包。

```sh
cp -R tests/extended themes/extended
godot --path . -- --theme=extended
```

新遊戲選單應有 12 個職業，第一個是 `class_17`。自由對戰的完整清單有 25 種陣獸，戰役第一關的敵方清單只有 `earth_7`。兩種模式的差異由[關卡設定](CAMPAIGN.md)決定。

## 載入與覆寫

`game/theme_pack.gd` 在初始化前依序採用命令列 `-- --theme=<id>`、專案設定 `themes/active` 和預設包。主題 ID 用英數字、底線或連字號。找不到資料夾或 manifest 的 ID 不符時，遊戲會警告並退回預設包。工具遇到未知 ID 會停止。執行中不切換主題。

`pack.json` 的 `id` 須與資料夾同名。`provides` 列出相對路徑供作者盤點，載入器按檔案是否存在解析。`skirmish_masters` 依序列出遭遇戰角色 ID，前兩位為預選角色，省略時列出所有開放遭遇戰的陣師。每個主題使用獨立的進度檔，預設包保留既有檔名。操作偏好共用。建議發佈的主題在 `pack.json` 設定 `"save_namespace": "harbor"`（1 到 32 個小寫英數字、底線或連字號）。設定後存檔固定叫 `harbor-auto.json`、`harbor-slot1.json` 等，開發時和打包成獨立遊戲後都相同，也不會覆蓋遊戲改用引擎之前的同名舊檔。沒有設定時，主題作為預設包（例如打包後）使用不加前綴的檔名，作為其他包時加上 `<id>-`。引擎不讀取也不轉換其他檔名的舊存檔，新增 `save_namespace` 後原本的存檔不會出現在讀檔清單，檔案本身保留不動。

`"standalone": true` 會關閉跨包查找。這種包須提供完整的介面設定、文字、戰役、遭遇戰及地圖。其他包可局部覆寫預設包。

| 內容 | 覆寫方式 |
|---|---|
| `theme.json`、`terms.json`、`protagonist.json`、`audio.json`、`dialogue/<id>.json` | 逐層合併物件。陣列整組替換，例如單一語言的地形名稱或一段戰前台詞。 |
| `creatures.json`、`classes.json`、`spells.json`、`masters.json` | 沿用既有 ID，逐欄、逐語言補齊顯示文字。未列入 `DISPLAY_FIELDS` 的欄位和額外 ID 不會進入戰鬥。美術提示留在包內供作者使用。 |
| `campaign.json`、`skirmish.json`、`maps/<id>.json`、`scenes/<id>.json` | 先取所選包的整份檔案。缺少時找預設包。全新關卡請用新 ID，避免誤用既有演出。兩邊都沒有演出腳本時，使用對話畫面。 |
| 圖像、字型、聲音 | `theme.json` 的 `roots`、`fonts.fallback`、`audio_root` 都相對於包根目錄。先找所選包的 PNG、SVG、字型、音樂 OGG 或音效 WAV，缺檔時用預設包自己的路徑。框飾使用 UI 目錄的 `frame_*.png` 和 `nine_slice.json`。 |

## 陣師與能力索引

在 `pack.json` 設定 `"skirmish_adjustment": 14` 可讓遭遇戰和編輯器試玩雙方使用職業能力表第 14 號索引。限整數 0–39，省略時沿用 `tuning.adjustment`（預設 0）。demo 選 14，讓每種職業至少有 88 MP，足以支付最貴的預設召喚費。新增更昂貴的陣獸時，請同步檢查職業表。能力與 MP 共用同一索引，沒有獨立的 MP 覆寫。戰役可[逐關指定雙方索引](CAMPAIGN.md)。

在 `balance/masters.json` 按 `data/rules/masters.json` 的既有 ID 覆寫 `class_id`、`creatures`、`skills` 中的一或多項。例如 `[{"id":"master_02","class_id":"class_03","creatures":["earth_1"]}]`。職業須存在，名單可用主題新增的陣獸，不能重複。空陣列代表不能召喚。戰役主角使用創角選定的職業，起始清單取自 `master_00`。遭遇戰一律開放全部陣獸。

### 新增戰役限定陣師

參考 [guest 主題](../themes/guest)，在 `balance/masters.json` 加入完整設定。新代號從 `master_17` 起，可跳號，不加前導零，不能與陣獸或法術重名。既有代號仍按欄位覆寫。

```json
[{"id":"master_17","class_id":"class_03","creatures":["earth_1","water_1"],"skills":["spell_bind"],"skirmish":false}]
```

- 在主題根目錄的 `masters.json` 提供同一 ID 的 `name.zh` 和 `name.en`。在 `campaign.json` 將該關的 `opponent_id` 設成 `master_17`。
- 依 `theme.json` 的 `roots` 放入 `portraits/master_17`、`avatars/master_17` 與 768×1152 的 `sprites/master_17_motion`。也可用 `sprites/master_17_front` 和 `sprites/master_17_back` 取代動作圖集。支援 PNG 或 SVG，打包時會檢查缺檔。
- `skirmish` 預設為 `true`。設為 `false` 時，即使列入 `pack.json` 的 `skirmish_masters` 也會從遭遇戰與編輯器試玩名單排除。名單不可重複，篩選後至少要有兩位。
- 新陣師 ID 會寫入戰局快照與重播，陣師設定納入平衡指紋。已有存檔的主題更新規則前，請先閱讀[存檔相容性說明](REPLAY.md)。

主題仍不能覆寫 `classes.json`、`tuning.json` 的規則。

## 自訂陣師法術

在 `balance/masters.json` 依選單順序指定最多六個不重複的法術 ID。省略 `skills` 會保留預設六招，空陣列則無法施法。戰役主角沿用 `master_00` 的法術。遭遇戰與地圖編輯器試玩也會讀取所選陣師的清單。

```json
[
  {"id":"master_00","skills":["spell_rime","spell_slate","spell_bind","spell_burst","spell_cleanse","spell_rise"]}
]
```

預設陣師法術保留動作編號 10–15。新增法術時，在 [balance/spells.json](../tests/extended/balance/spells.json) 設定 `"master":true`，選用 20 以上未使用的 `action`。陣獸不能引用陣師法術。在主題根目錄的 [spells.json](../tests/extended/spells.json) 依 ID 填寫各語言的 `name` 和 `description`，圖示可提供 `icon_<id>.png` 或在 [theme.json](../tests/extended/theme.json) 設定 `aliases`。

要核對順序，使用 [extended 的陣師設定](../tests/extended/balance/masters.json) 開始自由對戰，選「留在原地」後開啟法術選單。數字鍵由上到下對應 `skills`，與 `action` 編號無關。下圖第一招霜封是 `action` 36，按 **1** 即可選取。

![extended 的六招法術，依序為霜封、岩縛、凝結、震盪、淨化、漲水](screenshots/spells.png)

舊主題的 `terms.json` 可沿用 `short_spells`。這六段說明依內建法術的原始順序對應 ID，調整陣師的技能順序不會改變對應。同一主題、同一語言以 `spells.json` 的 `description` 優先。

狀態法術使用 `kind: 2`，每招選一個 `mask`。所有職業與能力索引的魔力加上 `correction` 都須落在 0–30。下表列出 `extended` 的設定。

| 法術 | 狀態 | `mask` | 主題色 | 畫面效果 |
|---|---|---:|---|---|
| 霜封 | 結凍 | 4 | `frost` | 原色透出，冰晶集中在輪廓 |
| 岩縛 | 石化 | 2 | `stone` | 灰石色階疊上細裂紋與苔斑 |
| 凝結 | 金屬化 | 1 | `alloy` | 斜向反光保留裝備明暗 |

引擎直接處理靜態圖、動作圖集與替代棋子，保留原輪廓和點選範圍。三種狀態都會暫停待機動作，解除後恢復，無須另畫素材。

![同一角色由左至右為原色、結凍、石化、金屬化](screenshots/statuses.png)

## 擴充陣獸、技能與基本攻擊

在所選主題的 `balance/` 下放入下列任一 JSON 陣列。先讀引擎預設，再按 ID 合併所選主題，不繼承其他主題的數值。既有 ID 只替換列出的欄位，包含 `levels` 在內的陣列整組替換。新 ID 要提供完整資料，按檔案順序附加。同一檔案的 ID 不得重複。陣獸與技能的 ID 必須符合 `[A-Za-z_][A-Za-z0-9_]*`，且不可與現有職業 ID 重複。

- `creatures.json` 的 `element` 是 earth、water、fire、sky 之一。每系數量可不同。`basic` 必須指向既有基本攻擊，`skill` 為 null 或已定義的陣獸技能 ID。也可以改用 `skills` 列出 1 到 3 個不重複的陣獸技能，兩個欄位不能同時使用；技能超過一個時，戰鬥中用清單選擇。`"named": true` 表示這是一位具名將領，不能放進任何召喚名單，也不會升級，用法見 [戰役文件](CAMPAIGN.md#具名援軍)。維持費須符合 `upkeep == (summon_mp + 7) >> 3`。例如 `[{"id":"earth_1","summon_mp":17,"upkeep":3}]`。
- `basics.json` 使用正整數 ID。`spells.json` 的 `action` 須唯一，10–15 保留給陣師法術，新增技能從 20 以上未使用的編號選取。沿用現有結算方式，指定位置的範圍攻擊半徑為 1，自身中心半徑可為 1 或 2。
- 啟動時一次驗證合併後的四張表。錯誤訊息會列出檔案與原因。存檔與重播應搭配相同的主題及數值版本使用。
- 範例見 [tests/extended](../tests/extended)。複製到 `themes/extended` 後用 `godot --path . -- --theme=extended` 試玩。主題根目錄的同名檔只提供顯示文字，缺少名稱時顯示 ID。`roster_check.py` 用合併後的召喚費用估算階級，每 16 MP 一階，無條件進位。這只用於陣容報告。

合併後的 `element`、`cycle`、`movement` 決定物種分類。職業的攻擊型態和距離由 `classes.json` 的 `type_code` 和 `basics.json` 取得。劇情保留原檔，劇情內的勝敗敘述只供顯示。

### 沿著範例新增一個陣獸

1. 在 [balance/basics.json](../tests/extended/balance/basics.json) 定義普攻 101，或重用已有的普攻。
2. 在 [balance/spells.json](../tests/extended/balance/spells.json) 定義 `skill_earth_7`。範例用 `action` 34、射程 3、消耗 8 MP。新增技能可組合現有結算方式，新的效果種類仍需修改核心。
3. 在 [balance/creatures.json](../tests/extended/balance/creatures.json) 設定 `earth_7` 的 `basic`、`skill`、三個等級的能力及移動資料。範例召喚消耗 16 MP，維持費為 2。
4. 在包根目錄的 [creatures.json](../tests/extended/creatures.json) 加入顯示文字。若要讓敵人在戰役中召喚，將 ID 列入該關的 `opponent_creatures`。

## 素材與缺檔處理

- demo 使用 `"body": []`，直接用 `fonts.fallback` 隨附的字型繪製內文，避免各機器的字寬不同。要優先使用系統字型，可在 `fonts.body` 列出字型名稱。更換後請檢查中英文在精簡版 HUD 的寬度。
- `theme.json` 的 `colors.gold` 只標示正在行動的單位。選單、對話和編輯器使用 `colors.accent`，舊版獨立包缺少此色時沿用 `colors.frost`。
- `protagonist.json` 可用 `"selectable": ["class_06", "class_03"]` 依序指定新遊戲可選的職業。`variants` 只列美術變體。清單須非空，職業 ID 必須存在且不可重複。省略時列出全部職業，設定錯誤時會警告並改用全部職業。demo 明列 18 種職業。預選 `class_04`，清單未包含時改選第一項。每頁最多 18 個選項，點標題旁的箭頭或以方向鍵跨頁。雷達圖以可選職業為比較範圍。可用滑鼠或方向鍵選職，按 Enter 開始。這項設定不影響 NPC 或舊存檔。
- 角色使用 `master_00` 等 ID，主角預設為 `hero_<gender>_<class_id>`。可在 `theme.json` 的 `hero_art` 按性別指定共用外觀。立繪放在 `portraits`，頭像放在 `avatars`。兩者缺圖時會顯示空框。
- `sprites/<id>_motion.png` 每格 96×96 像素，每列 8 格，共 12 列。正背面各 48 格，依序是待機、移動、攻擊、施法、受擊、倒下。主圖集畫朝畫面右方的兩個方向，朝左時預設左右鏡像，可另附第二張圖集，見下方說明。缺少圖集時使用 `<id>_front.png` 與 `<id>_back.png`，再缺圖就用元素色六角棋子。缺少的元素圖示也會顯示對應符號，其他圖示用問號。沒提供名稱的單位會顯示規則 ID。
- `audio.json` 依關卡和階段指定曲目。音樂放在 `music/<id>.ogg`，音效放在 `sfx/<id>.wav`。找不到的音訊保持靜音。demo 的選單、對話與戰鬥共用 `title`。

### 角色像素尺寸

在 `theme.json` 設定 `"piece_pixel_size": 0.022`，讓 80 像素高的角色與預設 40 像素角色等高。每像素預設佔 0.044 世界單位。圖集格數和腳底錨點 (48, 84) 維持不變。

混用新舊圖時，可在舊圖 `master_01_motion.png` 旁放 `master_01_motion.json`，內容為 `{"pixel_size": 0.044}`。優先讀取實際使用的圖集旁的設定，再套用主題值。兩者都須為有限正數。無效值在遊戲中會警告並回退，打包時會報錯。

點選、遮擋、透視輪廓和頭頂提示會跟著角色尺寸調整。使用非預設像素尺寸時，腳下光環依待機高度縮放，半徑限制在原本的 50% 到 100%。

### 第二張動作圖集

主圖集 `<id>_motion.png` 的正面與背面都朝畫面右方。角色朝左時，引擎預設把主圖集左右鏡像，持劍手、盾、背上的弩、不對稱的披風和花紋會跟著對調。要避免鏡像，可在主圖集旁放 `<id>_sheet_alt.png`，畫朝畫面左方的兩個方向。

- 排列與主圖集相同：每格 96×96 像素，每列 8 格，共 12 列。前 48 格是面向鏡頭，後 48 格是背向鏡頭，動作順序同樣是待機、移動、攻擊、施法、受擊、倒下。
- 腳底錨點固定為 (48, 84)，兩張相同。
- 法線圖放在 `<id>_sheet_alt_normal.png`，規格與主圖集的法線圖相同。
- 第二張可用 `<id>_sheet_alt.json` 設定 `pixel_size`，未設定時沿用主題值。實際的像素尺寸必須與主圖集相同。
- 角色朝畫面左方時改用第二張圖集，不再鏡像，鏡頭旋轉 0° 或 180° 都適用。過場、受擊和倒地使用相同規則，點選遮罩和遮擋判定也改用畫面上這張圖。
- 圖集尺寸或像素尺寸與主圖集不同時，遊戲會警告並改回鏡像。只有第二張、沒有主圖集時會警告並忽略。`pixel_size` 無效時打包會報錯。

### 角色光照與輪廓

角色與地形共用日夜光照與景深。預設戰場沒有點光源或霧，場景自行加入時角色也會受影響。法線圖可省略，沒有或尺寸不符時使用平面法線。將 `<id>_motion_normal.png` 放在原圖旁，尺寸、切格和方向須與原圖相同。第二張圖集用 `<id>_sheet_alt_normal.png`。靜態圖可分別提供 `<id>_front_normal.png` 與 `<id>_back_normal.png`。請用 OpenGL 切線空間（+Y 朝上，平面 RGB 為 128、128、255），匯入為法線圖。鏡像時引擎會同步翻轉法線。

demo 的 `theme.json` 使用 `"piece_outline": "ink"`，平時以 `colors.ink` 描邊，指向或選取時換成陣營色，行動中的單位優先顯示金色。輪廓與受擊、治療閃光不受日夜亮度影響。設為 `"side"` 可保留舊版外框，舊獨立包省略此欄位時沿用舊版。腳下圓環和菱形分別代表兩個陣營。

下圖使用同一版引擎。先比較白天旋轉前後的亮度，再看夜晚的暖光、受擊、治療和選取輪廓。右下角的距離霧只在截圖工具 [capture_lighting.gd](../tools/capture_lighting.gd) 中開啟，用來確認角色受霧影響時的樣子。戰場預設不開霧，`theme.json` 目前也沒有霧的設定。要在自己的場景使用霧，請在 [lens.gd](../game/battle/lens.gd) 建立的鏡頭 `environment` 啟用 `fog_enabled`，並依鏡頭距離調整密度與顏色。

![八種情境下的原色、結凍、石化和金屬化角色](screenshots/lighting.png)

若要比較兩個版本，請在新版專案根目錄使用 GPU 執行 [capture_lighting.gd](../tools/capture_lighting.gd)。將 `OLD` 換成已匯入資源的舊版專案目錄。第一條指令擷取舊版，第二條指令把新版排在右側。兩次都使用 demo 主題與同一份腳本。

```sh
godot --path OLD --script "$PWD/tools/capture_lighting.gd" -- "$PWD/baseline.png"
godot --script res://tools/capture_lighting.gd -- "$PWD/baseline.png" "$PWD/comparison.png"
```

### 鏡頭角度與落地感

`camera.pitch` 設定戰場鏡頭的俯角，可填 20 到 70 度，省略時是 41 度。角色直立補正、點選和遮擋判斷都跟著這個角度計算。

`grounding` 讓角色貼合地面，省略整個區塊時效果與舊版相同。四個欄位各自控制一種效果，填 0 或省略就關閉：

| 欄位 | 範圍 | 效果 |
| --- | --- | --- |
| `shadow_strength` | 0 到 1 | 依太陽方向投出的影子濃度 |
| `shadow_length` | 0 到 4 | 影子長度，以角色身高為 1 |
| `hop_height` | 0 到 1 | 移動每一步的跳躍高度（格） |
| `breath_amplitude` | 0 到 0.2 | 待機時呼吸的伸縮幅度 |

```json
{
  "camera": {"pitch": 35},
  "grounding": {"shadow_strength": 0.5, "shadow_length": 1.6, "hop_height": 0.12, "breath_amplitude": 0.015}
}
```

有 `grounding` 時，白天太陽會隨遊戲時間移動，早上影子朝西、傍晚朝東，正午最短。夜晚、室內與固定時段的關卡照舊。浮空角色的影子較淡、較遠也較模糊。站在水面、淺水、中水或深水格時角色下沉一點，水面以下不畫，並在腳邊顯示漣漪，一般和透視（被遮擋時）兩種畫法都會切齊水面。轉身時角色預設會先收窄再翻面，可用下面的 `turn` 換成別的轉身方式。過場角色也套用同樣的影子、跳步和漣漪。

可選素材放在 `terrain` 目錄：`ground_tuft.png` 是站在草地或濕地時腳邊的草叢，`ground_dust.png` 是落腳時揚起的塵土。沒有這兩張圖時就不顯示。

主題有 `grounding` 或 `scenery` 時，設定頁會多一列「場景裝飾」（完整、減量、關閉）。減量時草叢較少、漣漪和塵土較淡，關閉時不顯示漣漪和草叢，改回腳下圓形陰影。開啟「減少動態效果」或角色陣亡時，呼吸、跳步、轉身動畫與塵土都會停止，漣漪靜止不動。

`turn` 決定有 `grounding` 的角色怎麼轉身，戰鬥和過場共用同一個設定：

- `squash`：先收窄再翻面，省略時就是這個。
- `hop`：原地小跳一下，在最高點換成新的朝向，寬度不變。
- `instant`：立刻換成新的朝向，沒有動畫。

```json
"turn": "hop"
```

`hop` 和 `instant` 轉身時角色不會變窄，比較不像紙片翻面。有第二張動作圖集時，面向左邊的畫面同樣直接換成圖集裡的那一格。

最自然的做法是替角色多畫一張轉身過渡圖 `sprites/<id>_turn.png`，畫側身或 3/4 角度、朝畫面右方。有這張圖的角色轉身時不收窄，整段轉身都顯示這張圖，往左轉時自動左右鏡像，轉完再換成新的朝向；`hop` 時一樣會小跳。沒有這張圖的角色照 `turn` 的設定轉身，現有主題不受影響。

- 有動作圖集時，過渡圖是一格 96×96 像素，腳底錨點同樣是 (48, 84)，像素尺寸跟著圖集。尺寸不對時會警告並忽略。
- 用正背面靜態圖時，過渡圖的畫法與 `<id>_front.png` 相同，底邊置中站在格子上。
- 法線圖可放在 `<id>_turn_normal.png`。
- `instant`、「減少動態效果」和旋轉鏡頭時不顯示過渡圖，直接換成新的朝向。

### 過場景深

過場預設讓場上所有角色都保持清楚，只模糊比他們更近或更遠的地面和場景，焦點移動時會在短時間內平順過渡。`cutscene_focus` 可以換成其他做法：

- `cast`：場上所有角色都在焦點內，省略時就是這個。
- `speaker`：只有正在說話的角色清楚，其他人依距離模糊。
- `off`：過場不使用景深。

```json
"cutscene_focus": "speaker"
```

玩家在設定裡關閉景深時，不論這裡怎麼設都不模糊。戰鬥的景深不受影響。開啟「減少動態效果」時焦點直接切換，不做過渡。過場腳本可以用 `focus` 指令逐鏡改變這個設定，或讓物件保持清楚，見 [CAMPAIGN.md](CAMPAIGN.md#逐鏡景深)。

### 劇情解鎖提示

台詞、選項或戰鬥對話用 `unlocks` 解鎖陣獸或收藏品時，預設不顯示任何提示，演出交給主題自己安排（例如寫一句某角色把東西交給主角的台詞）。`theme.json` 加上下面這行，就會在那句台詞旁顯示「解鎖・名稱」或「收藏冊・名稱」；個別 `unlocks` 的 `notice` 可以覆蓋這個設定。詳見 [CAMPAIGN.md](CAMPAIGN.md#劇情中解鎖unlocks)。

```json
"unlock_notice": true
```

### 戰場場景組

`scenery` 可以定義多組戰場場景，省略時畫面與舊版相同。戰場依序採用關卡（`campaign.json` 的 `scenery`）、自由對戰時玩家選的場景組、地圖（地圖 JSON 的 `scenery`）、`default`。名稱不存在時跳到下一層，全部沒有時維持現有畫面。主題有場景組時，自由對戰的設定畫面會多一個場景選單，預設為「依地圖」。存檔會記下這場戰鬥用的場景組。

```json
"scenery": {
  "default": "harbor",
  "sets": {
    "harbor": {
      "name": {"zh": "港口", "en": "Harbor"},
      "side": "art/scenery/harbor/side.png",
      "bank": "art/scenery/harbor/bank.png",
      "terrain": {"terrain_plain": {"tops": ["art/scenery/harbor/plain_a.png", "art/scenery/harbor/plain_b.png"], "side": "art/scenery/harbor/plain_side.png"}},
      "vista": {"image": "art/scenery/harbor/far.png", "reverse": "art/scenery/harbor/far_back.png", "parallax": 0.15, "distance": 70, "height": 24, "lift": 0},
      "lights": [{"at": [0.42, 0.61], "color": "ffd27a", "size": 0.02}],
      "stars": 120,
      "night_light": [44, "89aaff", 0.74, "6478ae", "10182e"],
      "props": [{"image": "art/scenery/harbor/lamp.png", "terrain": ["terrain_plain"], "density": 0.2, "height": 1.2, "lit": true, "glow": "ffd27a"}]
    }
  }
}
```

| 欄位 | 說明 |
| --- | --- |
| `terrain.<地形ID>.tops` | 頂面變化圖，最多 16 張。每格依座標固定選一張，同一張地圖每次載入都一樣，不使用戰鬥亂數。缺檔的圖會略過，全部缺檔時用主題原本的地形圖。 |
| `side`、`terrain.<地形ID>.side`、`bank` | 側面材質。有地形專用的側面時優先使用，鄰接水格的陸地側面用 `bank`。沒有時用原本的 `cliff`。 |
| `vista` | 遠景預設對齊畫面上緣，寬度不足時水平重複，圖片與窗光同步平移。`parallax`（0 到 1）是鏡頭平移時遠景跟著移動的比例，`distance`（20 到 200）、`height`（2 到 100）、`lift`（-20 到 20）分別指定從鏡頭焦點往後的距離、圖高和相對上緣的偏移。正值上移，負值下移。旋轉 180° 時改用 `reverse`，沒有就把同一張圖錯開半張寬。 |
| `lights` | 遠景上的窗光或站燈。`at` 是遠景圖上的位置（0 到 1），`size` 是光暈半徑（0.001 到 0.2，以圖高為 1），最多 32 盞。夜晚全亮，清晨與黃昏半亮，時段改變時逐漸亮起或熄滅。 |
| `stars` | 夜空星點數量（0 到 400），畫在遠景透明的天空部分。沒有 `vista` 時也能只顯示星空。 |
| `night_light` | 這組場景的夜間主光，排列方式與 `lights` 的一列相同。 |
| `props` | 直立小物，每種一張圖、一個批次。`terrain` 列出可以放置的地形，`density`（0 到 1）是每格出現的機率，`height`（0.1 到 4）是高度，`lit` 的道具在夜間依 `glow` 發光。`light_radius`、`light_energy` 讓發光道具照亮周圍，見下方說明。最多 16 種。 |

`lit` 的道具可以再加上 `light_radius`（0 到 4 格，省略時 0，不照亮周圍）和 `light_energy`（0 到 4，省略時 1），像路燈一樣照亮周圍：

```json
{"image": "art/scenery/harbor/lamp.png", "terrain": ["terrain_plain"], "density": 0.1, "lit": true, "glow": "ffd27a", "light_radius": 2.5, "light_energy": 1.2}
```

半徑內的格子頂面會出現 `glow` 顏色的光暈，越靠近道具越亮，邊緣柔和淡出，相鄰路燈的光會疊加。站在光裡的角色和過場角色也會染上燈光。亮暗跟 `lights` 一樣：夜晚全亮，清晨與黃昏半亮，白天熄滅，時段改變時在戰鬥中逐漸亮起或熄滅；室內和固定時段的地圖照固定時段。所有光暈合成一個批次，不會每盞燈多一個光源。「場景裝飾」設為關閉時路燈和光暈都不顯示，減量時照常顯示。沒有 `lit` 或 `light_radius` 的道具與舊版相同。

預設整個道具的不透明部分都會發光。只想讓燈頭發光、燈柱維持暗色時，可加上 `glow_mask`：一張和 `image` 同樣大小的圖，白色的地方發光，黑色的地方照一般畫法不發光，中間的灰階部分發出一部分的光（透明的地方視為不發光）。尺寸不同或找不到圖時會警告，並改回整個道具發光。白天兩種寫法看起來都一樣。

道具的數量跟著「場景裝飾」：完整全部顯示，減量保留所有發光道具與一半其他道具，關閉時不顯示。每種道具只用一個批次，所以設定降低時實例數變少，繪製呼叫數不會增加。道具不影響點選，擋住目前操作或選取的角色時會變淡。戰前、戰後過場使用這一關的場景組，道具數量同樣跟著「場景裝飾」設定，見 [CAMPAIGN.md](CAMPAIGN.md#戰場場景)。

### 天氣圖片

地圖的 `weather`（見 [CAMPAIGN.md](CAMPAIGN.md#天氣)）預設用引擎畫的雨絲、雪花和霧。主題可以在 `theme.json` 用自己的圖片取代其中幾種，省略的種類照舊用內建畫法：

```json
"weather": {"rain": "art/weather/rain.png", "snow": "art/weather/snow.png", "fog": "art/weather/fog.png"}
```

每張圖以原尺寸平鋪整個畫面並持續捲動：雨往下斜落，雪緩緩下降，霧往側邊飄。請用透明背景的無縫圖。鍵名只能是 `rain`、`snow`、`fog`，路徑相對於主題目錄；鍵名不對或找不到圖片時發出警告並改用內建畫法。

### 介面框飾

`ornaments` 讓面板和抽屜加上框飾，省略時維持原本的細線與角點。圖片名稱和 `frame_*` 一樣是 UI 目錄裡的檔名，不含副檔名。

```json
"ornaments": {
  "corners": {"top_left": {"image": "corner_tl", "scale": 0.5}, "top_right": "corner_tr", "bottom_left": "corner_bl", "bottom_right": "corner_br"},
  "inset": {"image": "ornament_inset", "distance": 6},
  "texture": "panel_weave",
  "divider": "ornament_divider"
}
```

- `corners`：四角各自一張圖，`scale` 是 0.1 到 4。角飾會縮到面板外框的邊距內，最多佔面板短邊的三分之一，不會進入文字區。
- `inset`：內框九宮格圖，畫在面板內縮 `distance`（0 到 64）像素的位置，中央透明。邊距寫在 `nine_slice.json`，鍵就是圖片名稱。
- `texture`：可平鋪的底紋，只鋪在外框邊距和分隔線後方，文字區維持平色。
- `divider`：面板內的分隔線圖，高度超過 8 像素時會縮到 8 像素。直的分隔線使用同一張圖轉 90°。

框飾在面板之後、文字和按鈕之前繪製，不會蓋住文字，也不改變點選範圍。

### 量表外觀

`gauges` 讓戰鬥介面的量表改用圖片，省略時維持原本的平色長條。圖片名稱和 `ornaments` 一樣是 UI 目錄裡的檔名，不含副檔名。

```json
"gauges": {
  "hp":     {"frame": "gauge_hp_frame", "fill": "gauge_hp_fill", "empty": "gauge_hp_empty", "margins": [6, 3, 6, 3], "tint": true, "segments": true},
  "mp":     {"frame": "gauge_mp_frame", "fill": "gauge_mp_fill", "margins": [6, 3, 6, 3], "tint": true, "tick": "gauge_tick"},
  "income": {"fill": "gauge_thin_fill"},
  "upkeep": {"fill": "gauge_thin_fill"}
}
```

- 可設定的量表：`hp` 是單位資訊卡的 HP，`hp_timeline` 是行動順序頭像下的 HP 細條（省略時沿用 `hp`），`mp`、`income`、`upkeep` 是兩側狀態面板的 MP、收入和維持費。
- `fill` 畫在目前數值的長度上，`empty` 鋪滿整條量表當底。預設把圖片拉伸到該長度；`"crop": true` 時改為裁切，只顯示圖片對應的那一段。
- `tint: true` 時 `fill` 和 `empty` 會乘上原本的顏色：陣營色，或收入、維持費的顏色。HP 預覽的增減段一律套用原本的顏色，MP 變化的動畫和 MP 不足時維持費條的閃爍也照常顯示。
- `segments: true` 時 HP 每一點畫一張 `fill` 或 `empty`。
- `frame` 是九宮格外框，蓋在整條量表上，中央不繪製。`margins` 是 `[左, 上, 右, 下]`（0 到 256），省略時讀 `nine_slice.json` 裡同名圖片的邊距。量表比外框邊距還細時，外框會等比縮小。
- `height`（1 到 16）是量表在 1280×720 下的總高度（含外框），省略時沿用目前的高度：`mp` 10、`income` 和 `upkeep` 6、`hp` 8、`hp_timeline` 3 像素。HP 量表保持原本的中線。`hp_timeline` 沿用 `hp` 的圖片時不沿用它的高度和間距。
- `gap`（0 到 8）：`hp` 和 `hp_timeline` 是格與格的間距（預設 1）；`mp` 和 `income` 是這一列與下一列的間距（預設 2）。狀態面板依三列的高度和間距排列，需要時最多加高 8 像素，下方的面板一起往下移，再高就等比壓縮。
- 有 `frame` 時，`fill` 和 `empty` 畫在外框邊距的內側，數值也照內側寬度換算：數值 0 不畫填色，全滿時填色剛好到端蓋內緣。`"inset": false` 則讓填色鋪滿整條量表、由外框蓋在上面。`segments` 把內側寬度分成 10 格，最後一格貼齊內緣。
- 例如 MP 想要 10 像素的填色、上下各 1 像素的框和 10 像素的端蓋，可寫 `"height": 12, "margins": [10, 1, 10, 1]`。
- `tick`（只用於 `mp`）取代每 10 MP 的刻度線。刻度依 MP 填色的內側寬度定位，並跨過三列量表的高度。
- 缺少的欄位或找不到的圖片會改畫原本的長條，其他部分照常使用圖片。

`"hud": {"meter_padding": 2}`（0 到 8）在狀態面板最後一列量表下方多留空間，算在面板最多加高 8 像素之內。框住的量表貼著面板底框時可以用它拉開距離。

### 選單背景與標題

`menu` 讓標題、創角、選關、對話、設定等選單頁改用自己的背景圖和標題圖，省略時畫面與舊版完全相同。圖片名稱和 `ornaments` 一樣是 UI 目錄裡的檔名，不含副檔名。

```json
"menu": {
  "background": "menu_bg",
  "backgrounds": {"dialogue": "menu_bg_scroll"},
  "dim": 0.4,
  "title_logo": "title_logo"
}
```

- `background` 是所有選單頁共用的背景圖。圖片等比放大到蓋滿整個視窗（含加寬或加高的邊距），多出的部分從兩側平均裁掉，不會拉伸也不會露出空白。
- `backgrounds` 依頁面覆寫背景，鍵可用 `title`、`new`、`stages`、`defeat`、`dialogue`、`album`、`log`、`settings`、`save`、`continue`、`pause`。
- `rings`：同心圓和放射線不是必要的裝飾。沒有背景圖的頁面照舊畫出來，有背景圖的頁面預設不畫；設 `true` 一律畫，設 `false` 一律不畫。外框細線照常顯示。
- `dim`（0 到 1，預設 0）在背景圖上疊一層半透明的 `recess` 色，讓文字比較好讀。只在有背景圖的頁面生效。
- `title_logo` 讓標題頁改畫圖片取代標題文字，圖片等比縮放並置中在標題的位置。
- `title_subtitle`（預設 `true`）控制標題下方的第二語言副標題，`false` 時不顯示；有 `title_logo` 時圖片會延伸到副標題的位置。
- `title_art` 取代標題頁左側的主角立繪：填圖片名稱時改畫那張固定插圖（等比縮放在原立繪的範圍內），填 `false` 時不畫。省略時照舊依主角的性別和職業顯示立繪。
- 標題頁的四象圖示會先找 `title_earth`、`title_water`、`title_fire`、`title_sky`，找不到時沿用 HUD 的 `icon_<元素>`。這樣可以替標題準備大尺寸的版本，不影響 HUD 的小圖示。四象的相剋關係由引擎決定，主題只換圖、名稱和顏色。
- 戰役的關卡可以用 `dialogue_background` 指定該關對話頁的背景，見 [CAMPAIGN.md](CAMPAIGN.md#建立關卡)。
- 找不到的圖片或格式錯誤的欄位只發出警告，該項改用原本的畫法。

### 隱藏陣營編號

`"hud": {"side_numbers": false}` 讓戰鬥介面不顯示 P1、P2：狀態面板、單位資訊卡和開戰設定只顯示名稱，晶石格的歸屬改成陣營色的小方塊，滑鼠提示和戰鬥紀錄改用主角名稱。第三方的稱呼不變。`player_number` 設成空字串也有同樣效果。

隱藏編號時，請把 `wins` 改成含 `%s` 的文字，例如 `"%s 勝利"`，結算畫面就會填入勝方主角的名稱；含 `%d` 時仍填入編號。

### 格子標記與角色的前後

移動、攻擊、危險範圍、召喚落點和滑鼠停留的格子都畫在地面上，站在格子前方的角色會擋住標記；被擋住的部分只在角色身上留一條淡淡的細框，仍看得出位置。被較高的地形擋住時也一樣。想讓標記永遠畫在角色上面（舊的畫法），在 `theme.json` 加 `"hud": {"marks_on_top": true}`。

### 嚮導、特殊格與介面版面

以下欄位都可省略，省略時畫面與舊版相同。

- 過場中浮在主角身旁的嚮導可以在 `theme.json` 的 `companion` 設定自己的 `pixel_size`，以及 `offset: [左移, 上移]`（世界單位，從主角腳下算起，範圍 -4 到 4）。沒有 `pixel_size` 時沿用 `piece_pixel_size`，沒有 `offset` 時位置跟著嚮導的像素尺寸縮放。例如角色改用 0.022 時，可填 `"companion": {"pixel_size": 0.044}` 讓嚮導維持原本大小。
- `companion.presence` 預設 `"float"`，嚮導浮在主角身旁。設成 `"actor"` 時，嚮導在過場裡是一般角色：可以放進 `cast`，用 `enter`、`walk`、`face`、`act`、`emote`、`leave` 演出，不再浮在主角旁邊。它用 `sprites/<嚮導前綴去掉結尾底線>_motion.png` 這張動作圖集，例如前綴 `guide_` 讀 `guide_motion.png`，移動方式和主角相同。戰鬥中嚮導仍然不是棋子。
- `tile_styles` 以地形 ID 為鍵，替特定地形設定 `surface`（表面高度偏移，-0.2 到 0.2）和 `material`（主題內的 `.tres`、`.res`、`.material` 或 `.gdshader` 檔）。繪製、單位站立的位置和點選都使用同一個偏移。晶石格的材質必須是著色器，引擎會照常傳入 `base_color`、`side_color`、`tip_color`、`capture` 和 `owned` 表示佔領方。過場的 `wither` 會把這三個顏色（以及著色器有宣告時的 `old_` 版本）漸變成 `mist` 色；著色器若宣告 `uniform float fade`，引擎也會把它從 0 推到 1，用來關掉發光。

```json
"tile_styles": {"terrain_crystal1": {"surface": 0.04, "material": "art/terrain/crystal_gem.tres"}}
```

- `protagonist.json` 的 `columns`（1 到 4）指定職業選擇格的欄數，每頁六列。省略時依職業數量自動決定。
- 法術在 `spells.json` 可另外提供 `summary` 作為簡短說明，顯示在法術清單裡。完整的 `description` 仍用在滑鼠提示和詳細資訊。沒有 `summary` 時兩處都用 `description`。
- 教學和提示文字請描述元件本身，例如「橘色的維持費條」，不要寫它在畫面的哪個位置。主題調整版面後，寫死的位置會變成錯的說明。

## 介面語言

`terms.json` 的 `title` 語言鍵決定設定與戰鬥介面的切換順序。保留 `zh`、`en`，另外加入如 `"fr": "Le gué"`，再補上同一語言的名詞、角色與劇情。缺少額外語言的雙語欄位會沿用英文。請同步調整 `language` 和 `switch_lang` 以顯示下一個語言。

`player_number` 通常含一個 `%d`；不含 `%d` 時照原文顯示，空字串表示不加陣營編號。`tile_healing` 顯示地形回復量，`balance_mismatch` 是數值版本不符時的存檔提示。

## 工具與匯出

```sh
python3 tools/scenes.py --check --theme=extended
python3 tools/roster_check.py --theme=extended
```

過場檢查顯示 `0 scripts OK` 表示沒有獨立演出腳本，仍會檢查關卡的戰鬥對話。陣容報告中的 `tier gap` 是雙方階級差距提示。完整戰鬥數值驗證會在 Godot 載入主題時執行。

- `tools/theme_pack.py` 讓離線工具按相同慣例選包。scenes、build_maps、pixelize、music_gen、sfx_synth 都接受 `--theme=<id>`。產生器只寫所選包。過場檢查只驗證戰役用到的腳本，並會回報包內多出的腳本。demo 全用對話，預期為 0 份演出腳本。
- `tools/export_all.sh` 建立暫存專案，寫入選定 ID、開機圖、圖示與底色。只複製引擎、所選包及其需要的預設包，排除原稿、截圖和未使用的關卡。直接用編輯器匯出全部資源時不會執行此篩選。
- `tools/make_engine_repo.sh <dest>` 產生可直接開啟的 Hexpact Engine 原始碼副本，包含 demo、測試、工具與文件。目標目錄須不存在或為空，且不能位於要複製的目錄內。腳本不執行 Git 操作。
