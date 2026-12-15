# 引擎與主題包

## 邊界

- `core/` 以 `data/balance/` 為預設。此目錄保留匯入器產出的數值、成長、攻擊與技能、元素、地形、時間、傷害、AI 和 tuning。角色配備另放 `data/rules/masters.json`，避免重新匯入時蓋掉。
- `game/` 負責畫面、輸入、音訊播放與演出。畫面用合併後的規則 ID 對應文字與圖像。職業、召喚清單和數值不能由顯示資料提供。地圖、初始配置、關卡順序、援軍、對手和解鎖順序是關卡內容，沿用相同的戰鬥規則。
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

## 擴充陣獸、技能與基本攻擊

在所選主題的 `balance/` 下放入下列任一 JSON 陣列。先讀引擎預設，再按 ID 合併所選主題，不繼承其他主題的數值。既有 ID 只替換列出的欄位，包含 `levels` 在內的陣列整組替換。新 ID 要提供完整資料，按檔案順序附加。同一檔案的 ID 不得重複。陣獸與技能的 ID 必須符合 `[A-Za-z_][A-Za-z0-9_]*`，且不可與現有職業 ID 重複。

- `creatures.json` 的 `element` 是 earth、water、fire、sky 之一。每系數量可不同。`basic` 必須指向既有基本攻擊，`skill` 為 null 或已定義的陣獸技能 ID。維持費須符合 `upkeep == (summon_mp + 7) >> 3`。例如 `[{"id":"earth_1","summon_mp":17,"upkeep":3}]`。
- `basics.json` 使用正整數 ID。`spells.json` 的 `action` 須唯一，10–15 保留給陣師法術，新增陣獸技能從 20 以上未使用的編號選取。沿用現有結算方式，指定位置的範圍攻擊半徑為 1，自身中心半徑可為 1 或 2。
- 啟動時一次驗證合併後的三張表。若有錯誤，遊戲會在啟動日誌列出檔案與原因並停止。存檔與重播應搭配相同的主題及數值版本使用。
- 範例見 [tests/extended](../tests/extended)。複製到 `themes/extended` 後用 `godot --path . -- --theme=extended` 試玩。主題根目錄的同名檔只提供顯示文字，缺少名稱時顯示 ID。`roster_check.py` 依 ID 最後的數字尾碼估算階級，沒有數字尾碼的 ID 仍計入數量和 MP。

合併後的 element、cycle、movement 決定物種分類。職業的攻擊型態和距離由 classes 的 type_code 和 basics 取得。已移除文字表中重複的分類、射程及 tier 註記。17 位角色的職業和起始清單放在 `data/rules/masters.json`。劇情保留原檔，劇情內的勝敗敘述只供顯示。

`campaign.json` 的每一關可用 `opponent_creatures` 指定對手的召喚清單。由其他角色帶隊時（`player_master` 不是 `hero`），可用 `player_creatures` 指定我方清單。兩欄都只接受合併後的陣獸 ID 陣列，同一清單內不得重複。省略時沿用角色的起始清單，空陣列代表不能召喚。主角帶隊時一律使用已解鎖的清單。遭遇戰雙方皆可召喚合併後的全部陣獸，預設為 24 種。

## 素材與缺檔處理

- `theme.json` 的 `colors.gold` 只標示正在行動的單位。選單、對話和編輯器使用 `colors.accent`，舊版獨立包缺少此色時沿用 `colors.frost`。
- `protagonist.json` 可用 `"selectable": ["class_06", "class_03"]` 依序指定新遊戲可選的職業。`variants` 只列美術變體。清單須非空，職業 ID 必須存在且不可重複。沒有設定時沿用前 18 種職業，設定錯誤時會警告並沿用這份預設清單。預選 `class_04`，清單未包含時改選第一項。職業按鈕每欄最多六列，雷達圖以可選職業為比較範圍。可用滑鼠或方向鍵選職，按 Enter 開始。這項設定不影響 NPC 或舊存檔。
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
- 需要在移動後暫停演出時，改呼叫 `session.commit(cmd)`。成功後會取得移動和行動事件的獨立副本。演出結束後呼叫 `result = session.resolve()`，使用新回傳的 `result.events` 取得完整事件，包含先前的移動和行動。解散立即完成，不需呼叫 `resolve()`。沒有待結算指令時呼叫 `resolve()` 會回傳 `ok: false` 和 `reason: "no_pending_resolution"`。
- 待結算期間，`advance()`、`commit()` 和 `submit()` 回傳 `{"ok":false,"reason":"pending_resolution","events":[]}`，不會回傳代表終局的 `actor: -1`。`preview()` 將相同錯誤放在 `result`，`state` 為 null。此時無法存檔或開始錄製重播，快照及新錄製資料為空字典，狀態雜湊為空字串。請由原本的 Session 完成結算後再繼續。
- 要錄製時，在第一次推進時間前建立 `Replay.new(session)`（`core/battle_replay.gd`），改用 `recorder.submit(cmd)` 提交每一筆指令。只記錄成功的操作。將 `recorder.data` 以 JSON 存取，交給 `Replay.play(data)` 即可略過 AI 搜尋。成功回傳戰局及事件，失敗回傳第一個分歧步、預期值與實際值。第 0 步代表檔頭或起始快照錯誤。
- 重播格式與規則各自編版。變更欄位格式時更新 `VERSION`，變更會影響結算的公式、規則表或指令語意時更新 `RULES_VERSION`。每步 SHA-256 涵蓋快照與行動者，供比對模擬差異使用。存檔仍沿用 v1，讀取失敗時 `BattleSave.decode()` 回傳 null。

## 戰役中的對話

在 `dialogue/<stage>.json` 增加選用的 `battle` 陣列。可執行 `python3 tools/scenes.py --check --theme=<id>` 檢查，即使關卡沒有過場腳本也會驗證。每段使用關卡內唯一的非空字串 `id`。`lines` 至少一行，說話者和中英文文字沿用戰前對話格式，支援 `{hero}`。

```json
{
  "battle": [
    {
      "id": "hp_low",
      "when": {"type":"master_hp", "side":1, "at_most":3},
      "lines": [{"speaker":"master_01", "text":{"zh":"小心潮水，{hero}。","en":"Watch the tide, {hero}."}}]
    },
    {
      "id": "bridge",
      "when": {"type":"pylon", "pos":[4,1], "by":0},
      "lines": [{"speaker":"advisor", "text":{"zh":"橋頭已經亮了！","en":"The bridge is lit!"}}]
    }
  ]
}
```

- `{"type":"master_hp","target":"master_01","at_most":3}` 在指定陣師仍然存活且 HP 不高於門檻時觸發。`at_most` 為整數 1–9。也可沿用 `side` 指定我方（0）或敵方（1），與 `target` 擇一。
- `{"type":"death","target":"master_01"}` 只在本次行動造成指定陣師陣亡時觸發。致命一擊會略過該人物的低血量對話，播完陣亡對話才進入戰役結果畫面。
- `pylon` 的 `by` 使用 0（我方）或 1（敵方）。只在本次行動由指定一方佔領 `pos` 所在的水晶時觸發。座標為地圖的 `[x,y]`，從 0 起算。
- `{"type":"attack","by":"hero","target":"master_01","melee":true}` 在移動完成、傷害結算前播放。普攻或傷害法術涵蓋目標即符合，包含範圍法術。`melee` 為 true 時限定兩人距離為 1，省略時不限。互換 `by` 和 `target` 即可指定敵方出手。
- `{"type":"adjacent","a":"hero","b":"master_01"}` 在行動後檢查兩名陣師是否存活且相鄰，順序不限。指定人物時使用當關出場的陣師 ID。若雙方 ID 相同，請改用 `side` 判斷低血量，其他指定人物的條件無法區分雙方。`hero` 指 `master_00`，客座陣師帶隊時請填該角色的 ID。
- 玩家與 CPU 都可觸發對話。除 `attack` 外，各條件均在結算與動畫結束後檢查。每個時點依陣列順序播放，期間暫停時間軸。按 Enter、空白鍵或點擊畫面前進，按 Esc 或「跳過」只略過當前段落。
- 同一場戰鬥每段最多觸發一次。已觸發 ID 存在 `payload.battle.dialogue_fired`，舊檔省略時視為空陣列，重開戰局即清空。這些演出資料由遊戲層管理，不會寫入核心快照或重播雜湊。重播一律略過對話。
