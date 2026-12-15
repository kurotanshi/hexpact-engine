extends "fixture.gd"

const Main = preload("../game/main.gd")
const Battle = Main.Battle
const Saves = Main.Saves
const Replay = preload("../core/battle_replay.gd")
const PYLON := Vector2i(4,1)

class Story extends Main.Campaign:
	func dialogue(_index: int) -> Dictionary:
		return Style.Pack.json_at("res://tests/extended/dialogue/ford.json")

# Complete just the animation synchronously, keeping execute's turn boundary.
class TestBattle extends Battle:
	func animate(_old: State, _events: Array, _area: Array[Vector2i] = []) -> void:
		assert(exchange.is_empty())
		field.state = state

func stage(data: Dictionary = {}) -> Battle:
	var ui := TestBattle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = Story.new()
	ui.campaign.start("female","Iris","class_04")
	ui.lang = "en"
	ui.resume_data = data
	var tree: SceneTree = Engine.get_main_loop()
	tree.root.add_child(ui)
	ui.cpu = [false,false]
	return ui

func test_threshold_and_resume() -> bool:
	var ui := stage()
	var enemy := ui.state.units[1]
	enemy.hp = 4
	ui.play_dialogue([])
	assert(ui.exchange.is_empty())
	enemy.hp = 3
	var camera := ui.field.lens.following
	ui.play_dialogue([])
	assert(ui.exchange[0].text.contains("Iris") and ui.fired==["hp_low"])
	assert(ui.field.lens.following==Battle.Grid.center(ui.state.board,enemy.pos))
	ui.key(KEY_ENTER)
	assert(ui.line_index==1)
	ui.key(KEY_SPACE)
	assert(ui.field.lens.following==camera)
	var main := Main.new()
	main.add_child(main.menu)
	main.story = ui.campaign
	main.battle = ui
	var data := Saves.unpack("slot1",Saves.pack(main.payload()))
	main.free()
	ui.free()
	assert(data.battle.dialogue_fired==["hp_low"])
	for invalid: Variant in [false,["hp_low","hp_low"],[1],[""]]:
		var bad := data.duplicate(true)
		bad.battle.dialogue_fired = invalid
		assert(Saves.unpack("slot1",Saves.pack(bad)).is_empty())
	ui = stage(data.battle)
	ui.play_dialogue([])
	assert(ui.exchange.is_empty() and ui.fired==["hp_low"])
	ui.restart()
	assert(ui.fired.is_empty())
	ui.state.units[1].hp = 0
	ui.play_dialogue([])
	assert(ui.exchange.is_empty())
	ui.free()
	return true

func test_capture_event_required() -> bool:
	var ui := stage()
	ui.state.board.owners[PYLON] = 0
	ui.play_dialogue([])
	ui.play_dialogue([{"type":"capture","pos":PYLON,"side":1}])
	ui.play_dialogue([{"type":"capture","pos":Vector2i(6,1),"side":0}])
	assert(ui.fired.is_empty())
	ui.play_dialogue([{"type":"capture","pos":PYLON,"side":0}])
	assert(ui.fired==["bridge"])
	ui.key(KEY_ESCAPE)
	ui.free()
	return true

func test_exchanges_hold_turn_in_order() -> bool:
	var ui := stage()
	ui.actor.pos = PYLON
	ui.state.units[1].hp = 3
	var cmd := {"actor":0,"kind":"wait"}
	var session := Battle.Session.new(ui.state.clone())
	var recording := Replay.new(session)
	session.advance()
	assert(recording.submit(cmd).ok)
	var played := Replay.play(recording.data)
	assert(played.ok)
	ui.execute(cmd)
	assert(ui.phase==Battle.Phase.PLAY and ui.field.locked and ui.actor.serial==0)
	assert(ui.exchange[0].speaker=="master_01" and ui.line_index==0)
	ui.key(KEY_L)
	ui.key(KEY_F10)
	assert(ui.lang=="en" and not ui.pause_pending)
	ui.key(KEY_ESCAPE)
	assert(ui.exchange[0].speaker=="advisor" and ui.fired==["hp_low","bridge"])
	assert(ui.field.lens.following==Battle.Grid.center(ui.state.board,PYLON))
	assert(ui.actor.serial==0 and snapshot(ui.state)==snapshot(played.state))
	assert(Replay.state_hash(ui.session)==recording.data.steps[0].hash)
	ui.key(KEY_ENTER)
	assert(ui.actor.serial==1 and ui.phase==Battle.Phase.MOVE and ui.exchange.is_empty())
	ui.play_dialogue([{"type":"capture","pos":PYLON,"side":0}])
	assert(ui.exchange.is_empty())
	ui.free()
	return true

func test_cpu_action_and_skirmish() -> bool:
	var ui := stage()
	ui.cpu[0] = true
	ui.state.units[1].hp = 3
	ui.execute({"actor":0,"kind":"wait"})
	assert(ui.fired==["hp_low"] and ui.actor.serial==0)
	ui.key(KEY_ESCAPE)
	assert(ui.actor.serial==1)
	ui.free()
	ui = TestBattle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	ui.state.units[1].hp = 3
	ui.execute({"actor":0,"kind":"wait"})
	assert(ui.fired.is_empty() and ui.actor.serial==1)
	ui.free()
	return true

func test_invalid_exchange_and_dismissal() -> bool:
	var ui := stage()
	ui.state.units[1].hp = 1
	ui.triggers.push_front({"id":"bad","when":{"type":"master_hp","side":5,"at_most":1},"lines":[{}]})
	ui.triggers.push_front({"id":"bad_lines","when":{"type":"master_hp","side":1,"at_most":1},"lines":[{}]})
	ui.triggers.push_front(null)
	var minion := ui.state.create(0,"earth_1",Vector2i(2,3))
	ui.change(Battle.Phase.DISMISS)
	ui.dismiss_id = minion.serial
	var before := ui.state.clock
	ui.confirm_dismiss()
	assert(ui.fired==["hp_low"] and ui.phase==Battle.Phase.PLAY and not minion.alive())
	ui.key(KEY_ESCAPE)
	assert(ui.actor.serial==0 and ui.state.clock==before and ui.phase==Battle.Phase.MOVE)
	ui.free()
	return true
