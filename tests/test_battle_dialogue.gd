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
	var played: Array = []

	func animate_move(_event: Dictionary) -> void:
		assert(exchange.is_empty())

	func animate(_old: State, _events: Array, _area: Array[Vector2i] = []) -> void:
		assert(exchange.is_empty())
		played.append_array(_events)
		field.state = state

func stage(data: Dictionary = {}, job: String = "class_04") -> TestBattle:
	var ui := TestBattle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = Story.new()
	ui.campaign.start("female","Iris",job)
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

func test_move_then_strike() -> bool:
	var ui := stage()
	ui.actor.pos = Vector2i(7,2)
	var enemy := ui.state.units[1]
	enemy.pos = Vector2i(9,2)
	ui.execute({"actor":0,"kind":"attack","target":enemy.pos})
	assert(ui.fired.is_empty() and ui.played.is_empty())
	var cmd := {"actor":0,"kind":"attack","dest":Vector2i(8,2),"target":enemy.pos,"facing":2}
	var session := Battle.Session.new(ui.state.clone())
	var recording := Replay.new(session)
	session.advance()
	var expected := recording.submit(cmd)
	assert(expected.ok and Replay.play(recording.data).ok)
	ui.execute(cmd)
	assert(ui.fired==["duel"] and ui.field.locked and ui.played.is_empty())
	assert(ui.actor.pos==cmd.dest and ui.actor.facing==2 and enemy.hp==10)
	assert(ui.session.advance().reason=="pending_resolution" and not ui.session.submit(cmd).ok)
	var main := Main.new()
	main.add_child(main.menu)
	main.battle = ui
	assert(main.payload().is_empty())
	main.free()
	ui.key(KEY_ESCAPE)
	assert(ui.played==expected.events and enemy.hp<10 and ui.fired==["duel","meet"])
	ui.session.resolve()
	assert(Replay.state_hash(ui.session)==recording.data.steps[0].hash)
	ui.key(KEY_ENTER)
	assert(ui.actor.serial==1)
	ui.free()
	return true

func test_ranged_and_spell_targets() -> bool:
	for kind: String in ["attack","ranged","spell_burst","spell_bind","area","miss"]:
		var ui := stage({},"class_05")
		ui.actor.pos = Vector2i(7,2)
		var enemy := ui.state.units[1]
		enemy.pos = Vector2i(10,2)
		ui.state.mp[0] = 99
		var duel: Dictionary = ui.triggers[2]
		ui.triggers = [duel]
		var cmd := {"actor":0,"kind":"attack","target":enemy.pos}
		if kind!="attack":
			duel.when.erase("melee")
		if kind not in ["attack","ranged"]:
			cmd.kind = "cast"
			cmd.id = kind
		# The current master roster has only single-target damage spells.
		var original: Dictionary = B.spells.spell_burst
		if kind in ["area","miss"]:
			B.spells.spell_burst = original.duplicate()
			B.spells.spell_burst.radius = 1
			cmd.id = "spell_burst"
			cmd.target = Vector2i(9 if kind=="area" else 8,2)
		ui.execute(cmd)
		var fired := not ui.exchange.is_empty()
		if fired:
			assert(enemy.hp==10 and ui.state.mp[0]==99)
			ui.key(KEY_ESCAPE)
		B.spells.spell_burst = original
		assert(fired==(kind in ["ranged","spell_burst","area"]))
		assert(ui.played[0].type=="action" and ui.played[0].kind==cmd.kind)
		var hit := ui.played.any(func(e: Dictionary) -> bool: return e.type=="hp" and e.unit==1)
		assert(hit==(kind not in ["spell_bind","miss"]))
		ui.free()
	return true

func test_cpu_replay_with_and_without_dialogue() -> bool:
	var hashes: Array[String] = []
	for enabled: bool in [false,true]:
		var ui := stage()
		if not enabled:
			ui.triggers = []
		ui.state.rng = 123
		ui.actor.pos = Vector2i(8,2)
		ui.actor.hp = 1
		ui.state.units[1].pos = Vector2i(9,2)
		ui.state.mp[1] = 0
		ui.execute({"actor":0,"kind":"wait"})
		if enabled:
			ui.key(KEY_ESCAPE)
		assert(ui.actor.serial==1)
		ui.cpu[1] = true
		var cmd := Battle.CPU.choose(ui.state,1)
		var rng := ui.state.rng
		assert(cmd.kind=="attack" and cmd.target==ui.state.units[0].pos)
		ui.execute(cmd)
		if enabled:
			assert(ui.fired==["meet","counter"] and ui.state.units[0].hp==1)
			assert(ui.state.winner==State.ONGOING and ui.state.rng==rng)
			ui.key(KEY_ESCAPE)
		assert(ui.state.winner==1 and ui.state.rng==rng)
		hashes.append(var_to_str([cmd,ui.played,snapshot(ui.state)]).sha256_text())
		ui.free()
	return hashes[0]==hashes[1]

func test_named_hp_and_death() -> bool:
	var ui := stage()
	var enemy := ui.state.units[1]
	enemy.hp = 3
	var hp := {"type":"master_hp","target":"master_01","at_most":3}
	assert(ui.dialogue_subject(hp,[])==enemy.pos)
	hp.target = "hero"
	assert(ui.dialogue_subject(hp,[])==Battle.Grid.NONE)
	hp.side = 1
	assert(ui.dialogue_subject(hp,[])==Battle.Grid.NONE)
	var death := {"type":"death","target":"master_01"}
	var events: Array = []
	enemy.change_hp(-3,events)
	assert(ui.dialogue_subject(death,[])==Battle.Grid.NONE)
	assert(ui.dialogue_subject(death,[{"type":"death","unit":2}])==Battle.Grid.NONE)
	assert(ui.dialogue_subject(death,events)==enemy.pos)
	death.target = "hero"
	assert(ui.dialogue_subject(death,events)==Battle.Grid.NONE)
	ui.names[0] = ui.names[1]
	assert(ui.dialogue_master("master_01",true)==null)
	ui.free()
	return true

func test_last_words_before_victory() -> bool:
	var ui := stage()
	var results: Array[bool] = []
	ui.finished.connect(func(won: bool) -> void: results.append(won))
	ui.actor.pos = Vector2i(8,2)
	var enemy := ui.state.units[1]
	enemy.pos = Vector2i(9,2)
	enemy.hp = 1
	ui.execute({"actor":0,"kind":"attack","target":enemy.pos})
	assert(ui.fired==["duel"] and enemy.alive())
	ui.key(KEY_ENTER)
	assert(not enemy.alive() and ui.fired==["duel","farewell"])
	assert(ui.phase==Battle.Phase.PLAY and results.is_empty() and ui.dialogue_focus==enemy.pos)
	ui.key(KEY_ESCAPE)
	assert(ui.phase==Battle.Phase.END and results==[true])
	ui.free()
	return true
