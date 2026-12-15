# 用 BattleSession 操作戰鬥

[回到引擎文件](ENGINE.md) · [存檔與重播](REPLAY.md)

## 跑完第一個行動

將下列程式存為專案根目錄的 `first_turn.gd`，在匯入資源後執行 `godot --headless --path . --script res://first_turn.gd`。這個範例直接使用引擎預設數值與 demo 地圖。

```gdscript
extends SceneTree

const Board = preload("res://core/battle_map.gd")
const State = preload("res://core/battle_state.gd")
const Session = preload("res://core/battle_session.gd")

func _initialize() -> void:
	var board := Board.new()
	board.read("res://themes/demo/maps/ford.json")
	var state := State.new()
	if not state.setup_skirmish(board, 1, "class_00", "class_01"):
		quit(1)
		return
	var session := Session.new(state)
	var turn := session.advance()
	var cmd := {"actor":turn.actor, "kind":"wait"}
	var preview := session.preview(cmd)
	var result := session.submit(cmd)
	assert(result.ok and result == preview.result)
	print(result.events)
	quit()
```

`setup_skirmish` 的第三、四個參數可分別傳入職業 ID 或陣師資料，例如 `{"class_id":"class_00","skills":["spell_bind"]}`。遭遇戰仍開放全部陣獸。直接呼叫 `setup()` 時，在玩家的 `id` 旁加入 `skills`。省略時沿用預設六招，空陣列表示沒有法術。

`setup_skirmish` 第五個參數是雙方共用的能力索引（整數 0–39）。省略時沿用引擎預設 0。若要與遊戲及編輯器試玩一致，傳入 `preload("res://game/theme_pack.gd").skirmish_adjustment`，demo 使用 14。

`setup()` 和 `setup_skirmish()` 失敗仍回傳 `false`，可從 `state.setup_error` 取得失敗欄位、座標或原因。下一次初始化會清除訊息。

施法指令使用法術 ID。若陣師只配置了 `["spell_bind"]`，即使 MP 足夠也無法施放 `spell_rise`。用 [主題包的法術範例](THEME_PACK.md#自訂陣師法術) 新增法術後，還要把 ID 加入施法者的 `skills`。

## 指令與事件

每筆指令的 `actor` 是 `advance()` 回傳的單位序號。座標使用 `Vector2i`。可在一般指令中指定 `facing`（0–5），省略或填 -1 時自動決定朝向。

| `kind` | 必要資料 | 行為 |
|---|---|---|
| `wait` | 無 | 原地等待 |
| `move` | `dest` | 移動到指定格 |
| `attack` | `target` | 普攻，可加 `dest` 先移動 |
| `cast` | 技能 `id`，依技能提供 `target` | 可加 `dest`。自身中心可省略目標，全場技能不指定目標 |
| `summon` | 陣獸 `id` 和召喚格 `target` | 可加 `dest` 先移動 |
| `dismiss` | `target` 為己方陣獸序號 | 解散後陣師仍可行動 |

從 [Actions.legal_actions()](../core/actions.gd) 取得一般行動候選。檢查 `result.ok` 後才播放事件。時序事件在 `turn.events`，例如 `clock`、`hour`。一般指令的 `result.events` 依序包含可選的 `move`、`action`、各項效果和 `finish`，終局時還有帶 `winner` 的 `end` 事件。`hp` 的 `delta` 是變化量，`hp` 是變動後的值。地圖宣告了延後出現的第三方時，`turn.events` 會在出現的時刻帶有 `arrive` 事件，含新單位的 `unit` 與 `side`。判斷敵我請用 `state.allied(a, b)`，不要直接比較 `side`。

## 分段結算

- `core/battle_session.gd` 接受已開局或還原的戰局。呼叫 `advance()` 取得時序事件與行動者序號，序號為 -1 就停止。以 `preview(cmd)` 查看副本的 `state` 和 `result`，以 `submit(cmd)` 正式結算。一般指令成功後再推進時間。解散使用 `{"kind":"dismiss","actor":主角序號,"target":單位序號}`，成功後同一位主角仍可行動。
- 需要在移動後暫停演出時，改呼叫 `session.commit(cmd)`。成功後會取得移動和行動事件的獨立副本。演出結束後呼叫 `result = session.resolve()`，使用新回傳的 `result.events` 取得完整事件，包含先前的移動和行動。解散立即完成，不需呼叫 `resolve()`。沒有待結算指令時呼叫 `resolve()` 會回傳 `ok: false` 和 `reason: "no_pending_resolution"`。
- 待結算期間，`advance()`、`commit()` 和 `submit()` 回傳 `{"ok":false,"reason":"pending_resolution","events":[]}`，不會回傳代表終局的 `actor: -1`。`preview()` 將相同錯誤放在 `result`，`state` 為 null。此時無法存檔或開始錄製重播，快照及新錄製資料為空字典，狀態雜湊為空字串。請由原本的 Session 完成結算後再繼續。

例如一般攻擊可在兩次呼叫之間播放移動動畫和對話。下列函式可加入前面的腳本，`present` 由畫面提供，接受一個事件陣列。

```gdscript
func strike(session: Session, cmd: Dictionary, present: Callable) -> Dictionary:
	var partial := session.commit(cmd)
	if not partial.ok:
		return partial
	await present.call(partial.events)
	return session.resolve()
```

若已播放移動動畫，請避免再播放完整事件中的同一段移動。實際流程見 [Battle.execute()](../game/battle/battle.gd)，事件隔離與重複結算的測試見 [test_battle_session.gd](../tests/test_battle_session.gd)。
