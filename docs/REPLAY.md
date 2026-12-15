# 存檔與指令重播

[回到引擎文件](ENGINE.md) · [戰鬥 API](BATTLE_API.md)

## 選擇要保存的資料

| 目的 | 入口 | 保存內容 |
|---|---|---|
| 玩家繼續遊戲 | [Saves](../game/saves.gd) | 戰役進度、對戰設定，戰鬥中另含快照和已播放對話 ID |
| 還原單一戰局 | [BattleSave](../core/battle_save.gd) | 地圖、水晶、單位、時間、MP、亂數與勝負等核心狀態 |
| 重現操作與定位分歧 | [BattleReplay](../core/battle_replay.gd) | 初始快照、指令及每步狀態雜湊 |

先完成待結算的指令再保存。期間 `BattleSave.encode(state)` 和新建的錄製資料會回傳空字典，`Replay.state_hash(session)` 回傳空字串。新版玩家存檔與重播在外層記錄合併後數值的 SHA-256 指紋 `balance_hash`。版本不符時，存檔顯示數值版本不同，重播在第 0 步停止。舊版缺少指紋仍可載入，請自行確認主題與數值版本。設定檔與獨立戰局快照不做此檢查。

單位快照包含 `skills`。調整陣師法術的順序或內容會改變數值指紋，驗證舊重播時要使用錄製時的數值表。只改法術譯名、角色法線圖或 `piece_outline` 不會改變指紋。

## 錄製並播放一次 CPU 行動

將下列程式存為專案根目錄的 `replay_turn.gd`，在匯入資源後執行 `godot --headless --path . --script res://replay_turn.gd`。

```gdscript
extends SceneTree

const Board = preload("res://core/battle_map.gd")
const State = preload("res://core/battle_state.gd")
const Session = preload("res://core/battle_session.gd")
const Replay = preload("res://core/battle_replay.gd")
const CPU = preload("res://core/ai/cpu.gd")

func _initialize() -> void:
	var board := Board.new()
	board.read("res://themes/demo/maps/ford.json")
	var state := State.new()
	if not state.setup_skirmish(board, 1, "class_00", "class_01"):
		quit(1)
		return
	var session := Session.new(state)
	var recorder := Replay.new(session)
	var turn := session.advance()
	var cmd := CPU.choose(state, turn.actor)
	var result := recorder.submit(cmd)
	if not result.ok:
		quit(1)
		return
	var played := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
	if not played.ok:
		printerr(played.step, " ", played.expected, " ", played.actual)
		quit(1)
		return
	assert(played.events == turn.events + result.events)
	print(recorder.data.steps[0].hash)
	quit()
```

## 如何定位分歧

- 要錄製時，在第一次推進時間前建立 `Replay.new(session)`（`core/battle_replay.gd`），改用 `recorder.submit(cmd)` 提交每一筆指令。只記錄成功的操作。將 `recorder.data` 以 JSON 存取，交給 `Replay.play(data)` 即可略過 AI 搜尋。成功回傳戰局及事件，失敗回傳第一個分歧步、預期值與實際值。第 0 步代表檔頭或起始快照錯誤。
- 重播格式與規則各自編版。變更欄位格式時更新 `VERSION`，變更會影響結算的公式、規則表或指令語意時更新 `RULES_VERSION`。每步 SHA-256 涵蓋快照與行動者，供比對模擬差異使用。存檔仍沿用 v1，讀取失敗時 `BattleSave.decode()` 回傳 null。
- `initial` 是起始快照，`seed` 是錄製開始時的亂數狀態。每筆 `steps` 保存 `clock`、`rng`、`command` 和 `hash`。座標轉成 `[x,y]`，解散目標保留單位序號。
- CPU 搜尋也會消耗亂數，因此播放時在提交指令前還原該步的 `rng`。若第 N 步失敗，先查看 `steps[N-1]`，比對行動者、時間、指令合法性和數值版本。
- 重播略過戰鬥對話。雜湊涵蓋結算後的狀態，若要檢查中間事件的順序或數量，請像範例一樣另外比對事件陣列。

## 回歸測試

- `tests/test_ai.gd` 固定以種子 1 跑 demo 第一張遭遇戰地圖。每行記錄時鐘、亂數狀態和指令，最後一行資料是終局快照。起始名單（4 對 6）比對 `tests/golden/demo.json`，完整遭遇戰名單（24 對 24，固定使用原始索引 0）比對 `tests/golden/demo_skirmish.json`。兩種對局都會重跑 AI，另由指令檔重播，核對事件與狀態。
