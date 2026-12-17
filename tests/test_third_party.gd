extends "fixture.gd"

const Session = preload("../core/battle_session.gd")
const Replay = preload("../core/battle_replay.gd")
const Snapshot = preload("../core/battle_save.gd")
const Cpu = preload("../core/ai/cpu.gd")
const Scoring = preload("../core/ai/scoring.gd")

func party(allied: Variant, members: Array, extra: Dictionary = {}) -> Dictionary:
	var entry := {"allied_with":allied, "color":"#e8c547", "units":members}
	entry.merge(extra, true)
	return entry

func with_parties(parties: Array) -> State:
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	map.parties = parties
	var s: State = State.new()
	assert(s.setup(map, 1, [{"id":"class_00"}, {"id":"class_01"}]), s.setup_error)
	return s

func ally_guard() -> State:
	return with_parties([party(0, [{"creature":"earth_1","x":1,"y":3}, {"creature":"fire_1","x":0,"y":3}])])

func test_third_party_sides_and_relations() -> bool:
	var s := with_parties([party(0, [{"creature":"earth_1","x":1,"y":3}]), party(null, [{"creature":"water_1","x":4,"y":3}])])
	assert(s.units.size() == 4 and s.units[2].side == 2 and s.units[3].side == 3)
	assert(s.mp.size() == 4 and s.created == [1, 1, 1, 1])
	assert(s.allied(0, 2) and s.allied(2, 0) and not s.allied(1, 2))
	assert(not s.allied(3, 0) and not s.allied(3, 1) and not s.allied(3, 2) and s.allied(3, 3))
	# Hostile units face the nearer master. Allied ones face their ally's enemy.
	assert(s.units[2].facing == H.direction(Vector2i(1, 3), s.units[1].pos))
	return s.camp(2) == 0 and s.camp(3) == -1 and s.ai_mode(2) == "cpu"

func test_allied_third_party_costs_its_ally_nothing() -> bool:
	var plain := battle()
	var s := ally_guard()
	assert(s.mp == plain.mp + [0] and s.created.slice(0, 2) == plain.created)
	var flow := T.economy(s, 0)
	assert(flow.upkeep == 0 and flow.living.is_empty() and T.economy(s, 2).income == 0)
	var events: Array = []
	T.advance(s, 60, events)
	T.advance(plain, 60, [])
	assert(s.mp[0] == plain.mp[0] and s.mp[2] == 0)
	for e: Dictionary in events:
		assert(e.type != "arrears")
	return events.filter(func(e: Dictionary) -> bool: return e.type == "hour").size() == 2

func test_allied_third_party_attacks_enemies_only() -> bool:
	var s := ally_guard()
	var foe := s.create(1, "earth_1", Vector2i(2, 3))
	var friend := s.create(0, "earth_1", Vector2i(1, 2))
	assert(H.distance(friend.pos, Vector2i(1, 3)) == 1)
	var guard: Unit = s.units[2]
	activate(s, guard)
	var targets: Array = []
	for cmd: Dictionary in A.legal_actions(s, guard.serial, {guard.pos:0}):
		if cmd.kind == "attack":
			targets.append(cmd.target)
	assert(foe.pos in targets and friend.pos not in targets and s.units[3].pos not in targets)
	assert(S.legal(s, foe, foe.basic(), guard.pos))
	var before := s.mp.duplicate()
	assert(A.attack(s, guard.serial, foe.pos).ok)
	return foe.hp < 10 and s.mp == before

func zoc_for(allied: Variant, side: int) -> Dictionary:
	var s := with_parties([party(allied, [{"creature":"earth_1","x":2,"y":3}])])
	var walker := s.create(side, "earth_1", Vector2i(0, 3))
	var zoc: Dictionary = {}
	M.routes(s, walker, zoc)
	return zoc

func test_zone_of_control_follows_alliances() -> bool:
	# Allies never stop movement. A hostile third party stops both sides.
	var stop := Vector2i(1, 3)
	return not zoc_for(0, 0).has(stop) and zoc_for(0, 1).has(stop) and zoc_for(null, 0).has(stop) and zoc_for(null, 1).has(stop)

func test_hostile_third_party_attacks_both_sides() -> bool:
	var s := with_parties([party(null, [{"creature":"earth_1","x":1,"y":3}])])
	var blue := s.create(0, "earth_1", Vector2i(0, 3))
	var red := s.create(1, "earth_1", Vector2i(2, 3))
	var wild: Unit = s.units[2]
	activate(s, wild)
	var targets: Array = []
	for cmd: Dictionary in A.legal_actions(s, wild.serial, {wild.pos:0}):
		if cmd.kind == "attack":
			targets.append(cmd.target)
	assert(blue.pos in targets and red.pos in targets)
	# Both masters score the hostile unit as an enemy.
	for side: int in 2:
		var score := Scoring.new(s.clone(), s.units[side].serial)
		assert(score.hp_value(score.s.units[wild.serial], s.units[side].basic()) > 0)
	activate(s, wild)
	var cmd: Dictionary = Cpu.choose(s, wild.serial)
	# Either master or creature is fair game for a hostile unit.
	return cmd.kind == "attack" and cmd.target in [blue.pos, red.pos, s.units[0].pos, s.units[1].pos]

func test_third_party_joins_the_timeline() -> bool:
	var s := ally_guard()
	var order: Array[Unit] = T.upcoming(s)
	assert(order.size() == 4 and order[0].master() and order[1].master())
	# Equal waits keep creation order. Their own creature timing sets the wait.
	var row: Dictionary = B.creatures["earth_1"]
	assert(s.units[2].wait == (row.timing + s.units[2].stat("speed") - 1) / s.units[2].stat("speed"))
	var session := Session.new(s)
	var seen: Dictionary = {}
	for i: int in 12:
		var turn := session.advance()
		seen[s.units[turn.actor].side] = true
		assert(session.submit({"actor":turn.actor, "kind":"wait"}).ok)
	return seen.has(2) and s.winner == State.ONGOING

func test_hold_party_never_moves() -> bool:
	var s := with_parties([party(0, [{"creature":"earth_1","x":1,"y":3}], {"ai":"hold"})])
	var guard: Unit = s.units[2]
	activate(s, guard)
	var cmd: Dictionary = Cpu.choose(s, guard.serial)
	return cmd.get("dest", guard.pos) == guard.pos and cmd.kind != "move"

func test_third_party_save_load_and_continue() -> bool:
	var s := with_parties([party(0, [{"creature":"earth_1","x":1,"y":3}]), party(null, [{"creature":"water_1","x":4,"y":3}])])
	var session := Session.new(s)
	var recorder := Replay.new(session)
	for i: int in 3:
		var turn := session.advance()
		var cmd: Dictionary = Cpu.choose(s, turn.actor)
		assert(recorder.submit(cmd).ok)
	var saved := Snapshot.encode(s)
	assert(saved.board.parties.size() == 2 and saved.mp.size() == 4)
	var loaded := Snapshot.decode(JSON.parse_string(JSON.stringify(saved)))
	assert(loaded != null and snapshot(loaded) == snapshot(s) and loaded.teams == s.teams)
	# Both copies keep playing identically after the load.
	var b := Session.new(loaded)
	for i: int in 6:
		var ta := session.advance()
		var tb := b.advance()
		assert(ta.actor == tb.actor)
		if s.winner != State.ONGOING:
			break
		var cmd: Dictionary = Cpu.choose(s, ta.actor)
		assert(Cpu.choose(loaded, tb.actor) == cmd)
		assert(recorder.submit(cmd).ok and b.submit(cmd).ok)
	assert(snapshot(loaded) == snapshot(s))
	var played := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
	return played.ok and snapshot(played.state) == snapshot(s)

func test_snapshots_reject_bad_third_parties() -> bool:
	var s := ally_guard()
	var saved := Snapshot.encode(s)
	for change: Callable in [
			func(d: Dictionary) -> void: d.mp.pop_back(),
			func(d: Dictionary) -> void: d.created[2] = 5,
			func(d: Dictionary) -> void: d.mp[2] = 1,
			func(d: Dictionary) -> void: d.units[2].side = 3,
			func(d: Dictionary) -> void: d.board.parties[0].allied_with = 2,
			func(d: Dictionary) -> void: d.board.erase("parties")]:
		var bad := saved.duplicate(true)
		change.call(bad)
		assert(Snapshot.decode(bad) == null)
	return Snapshot.decode(saved) != null

func test_no_third_party_keeps_snapshots_unchanged() -> bool:
	var s := battle()
	var saved := Snapshot.encode(s)
	assert(not saved.board.has("parties") and saved.mp.size() == 2 and saved.created.size() == 2)
	return s.teams.is_empty() and Snapshot.decode(saved) != null

func test_late_arrival_spawns_on_the_clock() -> bool:
	var s := with_parties([party(0, [{"creature":"earth_1","x":0,"y":3}, {"creature":"fire_1","x":1,"y":3}], {"arrive_after":90})])
	assert(s.units.size() == 2 and s.created == [1, 1, 0])
	# Someone already stands on the first arrival tile.
	s.create(1, "earth_1", Vector2i(0, 3))
	var events: Array = []
	T.advance(s, 89, events)
	assert(s.units.size() == 3)
	T.advance(s, 1, events)
	var arrivals := events.filter(func(e: Dictionary) -> bool: return e.type == "arrive")
	assert(arrivals.size() == 2 and s.clock == B.tuning.start_clock + 90)
	assert(s.units[3].side == 2 and s.units[3].pos != Vector2i(0, 3) and s.units[4].pos == Vector2i(1, 3))
	assert(H.distance(s.units[3].pos, Vector2i(0, 3)) == 1)
	var loaded := Snapshot.decode(Snapshot.encode(s))
	T.advance(loaded, 600, [])
	return loaded.units.size() == 5

func test_third_party_crystals_follow_the_map() -> bool:
	var s := ally_guard()
	var crystal := Vector2i(3, 1)
	assert(s.board.owners[crystal] == 1)
	var guard: Unit = s.units[2]
	guard.pos = Vector2i(3, 2)
	activate(s, guard)
	assert(A.move(s, guard.serial, crystal).ok and s.board.owners[crystal] == 1)
	var capturing := with_parties([party(0, [{"creature":"earth_1","x":3,"y":2}], {"captures":true})])
	activate(capturing, capturing.units[2])
	assert(A.move(capturing, 2, crystal).ok and capturing.board.owners[crystal] == 0)
	var wild := with_parties([party(null, [{"creature":"earth_1","x":3,"y":2}], {"captures":true})])
	activate(wild, wild.units[2])
	var result := A.move(wild, 2, crystal)
	return result.ok and wild.board.owners[crystal] == -1 and result.events.any(func(e: Dictionary) -> bool: return e.type == "capture" and e.side == -1)

func test_third_party_casts_for_free() -> bool:
	var s := with_parties([party(0, [{"creature":"sky_1","x":1,"y":3}])])
	var helper: Unit = s.units[2]
	var foe := s.create(1, "earth_1", Vector2i(2, 3))
	activate(s, helper)
	var effect: Dictionary = B.spells["skill_sky_1"]
	assert(effect.mp == 4 and A.configured(helper, "skill_sky_1"))
	var before: int = s.mp[0]
	foe.flags |= 1
	foe.remaining = 30
	assert(A.cast(s, helper.serial, "skill_sky_1", foe.pos).ok == false)
	var mate := s.create(0, "earth_1", Vector2i(1, 2))
	mate.flags |= 1
	mate.remaining = 30
	activate(s, helper)
	assert(A.cast(s, helper.serial, "skill_sky_1", mate.pos).ok)
	assert(s.mp[2] == 0 and s.mp[0] == before and mate.remaining == 0)
	# A master's creature still pays from the master's MP.
	var own := s.create(0, "sky_1", Vector2i(0, 2))
	s.mp[0] = 3
	mate.flags |= 1
	mate.remaining = 30
	activate(s, own)
	return not A.cast(s, own.serial, "skill_sky_1", mate.pos).ok and Cpu.choose(s, own.serial).kind != "cast"

func test_third_party_never_decides_the_battle() -> bool:
	var s := with_parties([party(null, [{"creature":"earth_1","x":1,"y":3}])])
	var wild: Unit = s.units[2]
	var events: Array = []
	wild.change_hp(-10, events)
	s.check_end(2, events)
	assert(s.winner == State.ONGOING)
	s.units[0].change_hp(-10, events)
	s.units[1].change_hp(-10, events)
	s.check_end(2, events)
	assert(s.winner == 1)
	var allied := ally_guard()
	allied.units[0].change_hp(-10, events)
	allied.units[1].change_hp(-10, events)
	allied.check_end(2, events)
	return allied.winner == 1

func test_invalid_third_parties_are_rejected() -> bool:
	for entry: Variant in [
			"guard",
			party(2, [{"creature":"earth_1","x":1,"y":3}]),
			party(0, []),
			party(0, [{"creature":"nobody","x":1,"y":3}]),
			party(0, [{"creature":"earth_1","x":9,"y":3}]),
			party(0, [{"creature":"earth_1","x":1,"y":3,"facing":6}]),
			party(0, [{"creature":"earth_1","x":1,"y":3}], {"ai":"berserk"}),
			party(0, [{"creature":"earth_1","x":1,"y":3}], {"arrive_after":-1}),
			party(0, [{"creature":"earth_1","x":1,"y":3}], {"captures":1}),
			party(0, [{"creature":"earth_1","x":0,"y":1}]),
			party(0, [{"creature":"earth_1","x":3,"y":0}])]:
		var map: Board = Board.new()
		map.read("res://tests/maps/small.json")
		map.parties = [entry]
		var s: State = State.new()
		if s.setup(map, 1, [{"id":"class_00"}, {"id":"class_01"}]) or s.setup_error.is_empty():
			printerr("accepted ", entry)
			return false
	return true

func test_battle_screen_hands_third_parties_to_the_cpu() -> bool:
	const Battle = preload("../game/battle/battle.gd")
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var s := with_parties([party(0, [{"creature":"earth_1","x":1,"y":3}]), party(null, [{"creature":"water_1","x":4,"y":3}], {"color":""})])
	activate(s, s.units[2])
	# Free battles refuse third parties, so hand the screen a prepared campaign state.
	assert(ui.setup())
	ui.state = s
	ui.session = Session.new(s)
	ui.field.load_board(s, ui.names, true)
	ui.begin()
	assert(ui.actor.serial == 2 and ui.phase == Battle.Phase.PLAY and ui.scheduler.active != null)
	ui.scheduler.finish()
	assert(ui.by_cpu(2) and ui.by_cpu(3) and not ui.by_cpu(0))
	assert(ui.side_label(3) == ui.term("third_party") and ui.side_label(1) == ui.term("player_number") % 2)
	var Style = Battle.Style
	assert(Style.side(2) == Color("#e8c547") and Style.side(3) == Style.c("third") and Style.side_key(3) == "third")
	# A team's own map color reaches its text too (#64).
	assert(Style.side_key(2) == "party_0" and Style.c(Style.side_key(2)) == Color("#e8c547"))
	assert(Style.side(2) != Style.side(0) and Style.side(2) != Style.side(1) and Style.side(-1) == Style.c("neutral"))
	ui.free()
	return true

func test_free_battles_have_no_third_parties() -> bool:
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	map.parties = [party(0, [{"creature":"earth_1","x":1,"y":3}])]
	var s: State = State.new()
	assert(s.setup_skirmish(map, 1, "class_00", "class_01"))
	assert(s.teams.is_empty() and s.units.size() == 2 and s.mp.size() == 2 and map.parties.size() == 1)
	const Battle = preload("../game/battle/battle.gd")
	var ui := Battle.new()
	ui._ready()
	ui.resume_data = Snapshot.encode(ally_guard())
	var refused := not ui.setup()
	ui.free()
	return refused

func test_arrival_preempts_next_turn() -> bool:
	var s := with_parties([party(0,[{"creature":"earth_1","x":1,"y":3}],{"arrive_after":1})])
	for u: Unit in s.units:
		u.wait = 60
	var start := s.clock
	var turn := Session.new(s).advance()
	return turn.actor==2 and s.clock==start+38 and s.units[0].wait==22

func test_third_team_can_arrive_first() -> bool:
	var s := with_parties([
		party(0,[{"creature":"earth_1","x":0,"y":3}],{"arrive_after":10}),
		party(1,[{"creature":"fire_1","x":1,"y":3}],{"arrive_after":20}),
		party(null,[{"creature":"earth_1","x":2,"y":3}])])
	if not s or s.units.size()!=3 or s.units[2].side!=4:
		return false
	T.advance(s,20,[])
	return s.units.size()==5 and s.units[3].side==2 and s.units[4].side==3
