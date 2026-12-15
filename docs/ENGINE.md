# 引擎與主題包

## 邊界

- `core/` 只讀 `data/balance/`。此目錄保留匯入器產出的數值、成長、攻擊與技能、元素、地形、時間、傷害、AI 和 tuning，不經過主題搜尋。角色配備另放 `data/rules/masters.json`，避免重新匯入時蓋掉。
- `game/` 負責畫面、輸入、音訊播放與演出。畫面用固定的規則 ID 對應文字與圖像。職業、召喚清單和數值不能由顯示資料提供。地圖、初始配置、關卡順序、援軍、對手和解鎖順序是關卡內容，沿用相同的戰鬥規則。
- `themes/<id>/` 提供文字、劇情、地圖、造型、字型和音訊。主題選定後整個程序共用。專案以 `themes/base` 指定預設包。獨立引擎的預設包是 `demo`。

## 載入與覆寫

`game/theme_pack.gd` 在初始化前依序採用命令列 `-- --theme=<id>`、專案設定 `themes/active` 和預設包。主題 ID 用英數字、底線或連字號。找不到資料夾或 manifest 的 ID 不符時，遊戲會警告並退回預設包。工具遇到未知 ID 會停止。執行中不切換主題。

`pack.json` 的 `id` 須與資料夾同名。`provides` 列出相對路徑供作者盤點，載入器按檔案是否存在解析。`skirmish_masters` 依序列出遭遇戰角色 ID，前兩位為預選角色，省略時列出全部。每個主題使用獨立的進度檔，預設包保留既有檔名。操作偏好共用。

`"standalone": true` 會關閉跨包查找。這種包須提供完整的介面設定、文字、戰役、遭遇戰及地圖。其他包可局部覆寫預設包。

| 內容 | 覆寫方式 |
|---|---|
| `theme.json`、`terms.json`、`protagonist.json`、`audio.json`、`dialogue/<id>.json` | 逐層合併物件。陣列整組替換，例如單一語言的地形名稱或一段戰前台詞。 |
| `creatures.json`、`classes.json`、`spells.json`、`masters.json` | 沿用既有 ID，逐欄、逐語言補齊顯示文字。未列入 `DISPLAY_FIELDS` 的欄位和額外 ID 不會進入戰鬥。美術提示留在包內供作者使用。 |
| `campaign.json`、`skirmish.json`、`maps/<id>.json`、`scenes/<id>.json` | 先取所選包的整份檔案。缺少時找預設包。全新關卡請用新 ID，避免誤用既有演出。兩邊都沒有演出腳本時，使用對話畫面。 |
| 圖像、字型、聲音 | `theme.json` 的 `roots`、`fonts.fallback`、`audio_root` 都相對於包根目錄。先找所選包的 PNG、SVG、字型、音樂 OGG 或音效 WAV，缺檔時用預設包自己的路徑。框飾使用 UI 目錄的 `frame_*.png` 和 `nine_slice.json`。 |

`data/balance/creatures.json` 的 element、cycle、movement 是唯一生效的物種分類。職業的攻擊型態和距離由 classes 的 type_code 和 basics 取得。已移除文字表中重複的分類、射程及 tier 註記。17 位角色的職業和起始清單放在 `data/rules/masters.json`。劇情保留原檔，劇情內的勝敗敘述只供顯示。

`campaign.json` 的每一關可用 `opponent_creatures` 指定對手的召喚清單。由其他角色帶隊時（`player_master` 不是 `hero`），可用 `player_creatures` 指定我方清單。兩欄都只接受 `data/balance/creatures.json` 內的 ID 陣列，同一清單內不得重複。省略時沿用角色的起始清單，空陣列代表不能召喚。主角帶隊時一律使用已解鎖的清單。遭遇戰雙方都能召喚全部 24 種陣獸。

## 素材與缺檔處理

- `theme.json` 的 `colors.gold` 只標示正在行動的單位。選單、對話和編輯器使用 `colors.accent`，舊版獨立包缺少此色時沿用 `colors.frost`。
- 角色使用 `master_00` 等 ID，主角預設為 `hero_<gender>_<class_id>`。可在 `theme.json` 的 `hero_art` 按性別指定共用外觀。立繪放在 `portraits`，頭像放在 `avatars`。兩者缺圖時會顯示空框。
- `sprites/<id>_motion.png` 每格 96×96 像素，每列 8 格，共 12 列。正背面各 48 格，依序是待機、移動、攻擊、施法、受擊、倒下。缺少圖集時使用 `<id>_front.png` 與 `<id>_back.png`，再缺圖就用元素色六角棋子。缺少的元素圖示也會顯示對應符號，其他圖示用問號。沒提供名稱的單位會顯示規則 ID。
- `audio.json` 依關卡和階段指定曲目。音樂放在 `music/<id>.ogg`，音效放在 `sfx/<id>.wav`。找不到的音訊保持靜音。demo 的選單、對話與戰鬥共用 `title`。

## 工具與匯出

- `tools/theme_pack.py` 讓離線工具按相同慣例選包。scenes、build_maps、pixelize、music_gen、sfx_synth 都接受 `--theme=<id>`。產生器只寫所選包。過場檢查只驗證戰役用到的腳本，並會回報包內多出的腳本。demo 全用對話，預期為 0 份演出腳本。
- `tools/export_all.sh` 建立暫存專案，寫入選定 ID、開機圖、圖示與底色。只複製引擎、所選包及其需要的預設包，排除原稿、截圖和未使用的關卡。直接用編輯器匯出全部資源時不會執行此篩選。
- `tools/make_engine_repo.sh <dest>` 產生可直接開啟的 Hexpact Engine 原始碼副本，包含 demo、測試、工具與文件。目標目錄須不存在或為空，且不能位於要複製的目錄內。腳本不執行 Git 操作。
- `tests/test_ai.gd` 固定以種子 1 跑 demo 第一張遭遇戰地圖。每行記錄時鐘、亂數狀態和指令，最後一行資料是終局快照。起始名單（4 對 6）比對 `tests/golden/demo.json`，正式遭遇戰（24 對 24）比對 `tests/golden/demo_skirmish.json`。兩種對局都會重跑 AI，另由指令檔重播，核對事件與狀態。

## 戰局、預覽與指令重播

- `core/battle_session.gd` 接受已開局或還原的戰局。呼叫 `advance()` 取得時序事件與行動者序號，序號為 -1 就停止。以 `preview(cmd)` 查看副本的 `state` 和 `result`，以 `submit(cmd)` 正式結算。一般指令成功後再推進時間。解散使用 `{"kind":"dismiss","actor":主角序號,"target":單位序號}`，成功後同一位主角仍可行動。
- 要錄製時，在第一次推進時間前建立 `Replay.new(session)`（`core/battle_replay.gd`），改用 `recorder.submit(cmd)` 提交每一筆指令。只記錄成功的操作。將 `recorder.data` 以 JSON 存取，交給 `Replay.play(data)` 即可略過 AI 搜尋。成功回傳戰局及事件，失敗回傳第一個分歧步、預期值與實際值。第 0 步代表檔頭或起始快照錯誤。
- 重播格式與規則各自編版。變更欄位格式時更新 `VERSION`，變更會影響結算的公式、規則表或指令語意時更新 `RULES_VERSION`。每步 SHA-256 涵蓋快照與行動者，供比對模擬差異使用。存檔仍沿用 v1，讀取失敗時 `BattleSave.decode()` 回傳 null。
