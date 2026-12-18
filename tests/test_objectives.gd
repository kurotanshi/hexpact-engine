extends "fixture.gd"

# Win and lose conditions (#55).

const Objectives = preload("../core/objectives.gd")
const Snapshot = preload("../core/battle_save.gd")
const Scoring = preload("../core/ai/scoring.gd")
const CPU = preload("../core/ai/cpu.gd")
const Session = preload("../core/battle_session.gd")
const Campaign = preload("../game/campaign.gd")
const Battle = preload("../game/battle/battle.gd")

const GATE := {"side":1,"creature":"earth_1","x":3,"y":3,"id":"gate"}
const ESCORT := {"side":0,"creature":"earth_1","x":1,"y":3,"id":"escort"}

func board(objectives: Dictionary, placements: Array = [], parties: Array = []) -> Board:
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	map.placements = placements
	map.parties = parties
	map.objectives = objectives
	return map

func fight(objectives: Dictionary, placements: Array = [], parties: Array = []) -> State:
	var s: State = State.new()
	assert(s.setup(board(objectives, placements, parties), 1, [{"id":"class_00"}, {"id":"class_01"}]), s.setup_error)
	return s

func ending(events: Array) -> Dictionary:
	for event: Dictionary in events:
		if event.type == "end":
			return event
	return {}

func test_objectives_are_checked() -> bool:
	var map := board({}, [GATE])
	var bad := [
		[], {}, {"win":[]}, {"draw":[{"type":"survive_until","minutes":60}]},
		{"win":[{"type":"survive_until","minutes":0}]},
		{"win":[{"type":"survive_until","minutes":60,"extra":1}]},
		{"win":[{"type":"reach","tiles":[[9,9]],"side":0}]},
		{"win":[{"type":"reach","tiles":[[1,1],[1,1]],"side":0}]},
		{"win":[{"type":"reach","tiles":[[1,1]]}]},
		{"win":[{"type":"reach","tiles":[[1,1]],"side":0,"unit":"gate"}]},
		{"win":[{"type":"reach","tiles":[[1,1]],"unit":"gate","master":true}]},
		{"win":[{"type":"unit_dead","unit":"nobody"}]},
		{"lose":[{"type":"unit_dead","unit":"gate","text":"gate"}]},
	]
	for value: Variant in bad:
		assert(not Objectives.error(value, map).is_empty(), str(value))
	var good := {"win":[{"type":"unit_dead","unit":"gate"},{"type":"reach","tiles":[[1,1]],"side":0,"master":true}],
		"lose":[{"type":"survive_until","minutes":600,"text":{"zh":"天亮","en":"Dawn"}}]}
	assert(Objectives.error(good, map).is_empty())
	var s: State = State.new()
	var rejected := not s.setup(board({"win":[{"type":"unit_dead","unit":"nobody"}]}), 1, [{"id":"class_00"}, {"id":"class_01"}])
	return rejected and s.setup_error.contains("unknown unit")

func test_holding_out_until_a_time() -> bool:
	var s := fight({"win":[{"type":"survive_until","minutes":150}]})
	var events: Array = []
	T.advance(s, 400, events)
	var end := ending(events)
	assert(s.winner == 0 and s.clock == s.board.start_time + 150)
	assert(end.objective == "win" and end.index == 0)
	# Nobody acts once a condition ends the battle.
	return T.next(s) == null and T.advance_to_turn(s, []) == null

func test_time_limit_and_a_tie_on_the_clock() -> bool:
	var limit := fight({"lose":[{"type":"survive_until","minutes":90}]})
	T.advance(limit, 200, [])
	var tie := fight({"win":[{"type":"survive_until","minutes":60}],"lose":[{"type":"survive_until","minutes":60}]})
	var events: Array = []
	T.advance(tie, 200, events)
	return limit.winner == 1 and tie.winner == 1 and ending(events).objective == "lose"

func test_reaching_tiles() -> bool:
	var s := fight({"win":[{"type":"reach","tiles":[[1,1]],"side":0,"master":true}]})
	activate(s, s.units[0])
	var result := A.move(s, 0, Vector2i(1, 1))
	assert(result.ok and s.winner == 0 and ending(result.events).objective == "win")
	# Any unit of the side counts unless master is set.
	var any := fight({"lose":[{"type":"reach","tiles":[[4,3]],"side":1}]})
	var runner := any.create(1, "earth_1", Vector2i(5, 3))
	activate(any, runner)
	assert(A.move(any, runner.serial, Vector2i(4, 3)).ok and any.winner == 1)
	var named := fight({"win":[{"type":"reach","tiles":[[2,3]],"unit":"escort"}]}, [ESCORT])
	var escort: Unit = named.units[2]
	activate(named, escort)
	return A.move(named, escort.serial, Vector2i(2, 3)).ok and named.winner == 0

func test_a_named_unit_falls() -> bool:
	var s := fight({"win":[{"type":"unit_dead","unit":"gate"}]}, [GATE])
	var events: Array = []
	s.units[2].change_hp(-10, events)
	s.check_end(0, events)
	assert(s.winner == 0 and ending(events).objective == "win")
	# Dismissing the escort loses the battle.
	var guarded := fight({"lose":[{"type":"unit_dead","unit":"escort"}]}, [ESCORT])
	activate(guarded, guarded.units[0])
	var result := A.dismiss(guarded, 0, 2)
	return result.ok and guarded.winner == 1 and ending(result.events).objective == "lose"

func test_third_party_members_have_ids() -> bool:
	var villagers := {"allied_with":0, "units":[{"creature":"earth_1","x":2,"y":3,"id":"villagers"}]}
	var s := fight({"lose":[{"type":"unit_dead","unit":"villagers"}]}, [], [villagers])
	assert(Objectives.unit_for(s, "villagers") == s.units[2])
	var events: Array = []
	s.units[2].change_hp(-10, events)
	s.check_end(2, events)
	assert(s.winner == 1)
	# A third-party id may not repeat a placement's.
	var clash := {"allied_with":0, "units":[{"creature":"earth_1","x":2,"y":3,"id":"escort"}]}
	var twice: State = State.new()
	assert(not twice.setup(board({}, [ESCORT], [clash]), 1, [{"id":"class_00"}, {"id":"class_01"}]))
	# A late team's member is not there yet, so it has not fallen.
	var late := {"allied_with":0, "arrive_after":120, "units":[{"creature":"earth_1","x":2,"y":3,"id":"villagers"}]}
	var waiting := fight({"lose":[{"type":"unit_dead","unit":"villagers"}]}, [], [late])
	return Objectives.unit_for(waiting, "villagers") == null and Objectives.first(waiting, "lose") < 0

func test_masters_come_first_and_ties_go_against_the_actor() -> bool:
	var s := fight({"win":[{"type":"unit_dead","unit":"gate"}]}, [GATE])
	var events: Array = []
	s.units[2].change_hp(-10, events)
	s.units[0].change_hp(-10, events)
	s.check_end(0, events)
	assert(s.winner == 1 and not ending(events).has("objective"))
	var both := {"win":[{"type":"unit_dead","unit":"gate"}],"lose":[{"type":"unit_dead","unit":"escort"}]}
	var first := fight(both, [ESCORT, GATE])
	first.units[2].change_hp(-10, [])
	first.units[3].change_hp(-10, [])
	first.check_end(0, [])
	var second := fight(both, [ESCORT, GATE])
	second.units[2].change_hp(-10, [])
	second.units[3].change_hp(-10, [])
	second.check_end(1, [])
	return first.winner == 1 and second.winner == 0

func test_snapshots_keep_objectives() -> bool:
	var plain := Snapshot.encode(battle())
	assert(not plain.board.has("objectives"))
	var objectives := {"win":[{"type":"unit_dead","unit":"gate"}]}
	var s := fight(objectives, [GATE])
	var data := Snapshot.encode(s)
	assert(data.board.objectives == objectives)
	var copy := Snapshot.decode(data)
	assert(copy and copy.board.objectives == objectives)
	# A battle a condition ended loads with the loser's master alive.
	s.units[2].change_hp(-10, [])
	s.check_end(0, [])
	var done := Snapshot.encode(s)
	assert(Snapshot.decode(done) != null)
	done.board.erase("objectives")
	assert(Snapshot.decode(done) == null)
	var broken := Snapshot.encode(fight(objectives, [GATE]))
	broken.board.objectives = {"win":[{"type":"unit_dead","unit":"nobody"}]}
	return Snapshot.decode(broken) == null

func test_free_battles_drop_conditions_on_teams() -> bool:
	var villagers := {"allied_with":0, "units":[{"creature":"earth_1","x":2,"y":3,"id":"villagers"}]}
	var map := board({"win":[{"type":"survive_until","minutes":60}],"lose":[{"type":"unit_dead","unit":"villagers"}]}, [], [villagers])
	var s: State = State.new()
	assert(s.setup_skirmish(map, 1, "class_00", "class_01"), s.setup_error)
	return s.board.objectives == {"win":[{"type":"survive_until","minutes":60}]} and s.teams.is_empty()

func test_cpu_heads_for_objectives() -> bool:
	var s := fight({"win":[{"type":"reach","tiles":[[2,3]],"side":0,"master":true}]})
	var runner := Scoring.new(s, 0)
	assert(runner.goals.size() == 1 and runner.goals[0] == Vector2i(2, 3))
	# The other side guards the tiles beside its usual goals.
	var guard := Scoring.new(s, 1)
	assert(Vector2i(2, 3) in guard.goals and s.units[0].pos in guard.goals)
	var hunt := fight({"win":[{"type":"unit_dead","unit":"gate"}]}, [GATE])
	var hunter := Scoring.new(hunt, 0)
	var keeper := Scoring.new(hunt, 1)
	var none := Scoring.new(battle(), 0)
	return Vector2i(3, 3) in hunter.goals and hunter.marked.has(2) and Vector2i(3, 3) in keeper.goals \
		and not keeper.marked.has(2) and keeper.spared.has(2) and none.marked.is_empty()

# Whichever side the CPU plays, it spares a unit whose death makes it lose and
# hunts an enemy that would make it lose by arriving.
func test_cpu_spares_a_losing_kill_and_hunts_a_threat() -> bool:
	var bandits := {"allied_with":null, "units":[{"creature":"earth_1","x":2,"y":3,"id":"bandit"}]}
	var s := fight({"lose":[{"type":"unit_dead","unit":"bandit"}]}, [], [bandits])
	var bandit: Unit = s.units[2]
	bandit.hp = 1
	var mine := Scoring.new(s, 0)
	var theirs := Scoring.new(s, 1)
	var spared: bool = mine.spared.has(bandit.serial) and not mine.marked.has(bandit.serial) \
		and mine.hp_value(bandit, s.units[0].basic()) < 0
	var hunted: bool = theirs.marked.has(bandit.serial) and theirs.hp_value(bandit, s.units[1].basic()) > 0
	# The gate reaching [0, 3] makes side 0 lose: side 0 hunts it, side 1 does not.
	var runner := fight({"lose":[{"type":"reach","tiles":[[0,3]],"unit":"gate"}]}, [GATE])
	var hunter := Scoring.new(runner, 0)
	var escort := Scoring.new(runner, 1)
	var threat: bool = hunter.marked.has(2) and runner.units[2].pos in hunter.goals and Vector2i(0, 3) in hunter.goals \
		and not escort.marked.has(2)
	# A unit of its own whose arrival would lose keeps away from the tiles.
	var own := fight({"lose":[{"type":"reach","tiles":[[0,3]],"unit":"escort"}]}, [ESCORT])
	var away: bool = Vector2i(0, 3) not in Scoring.new(own, 2).goals and Scoring.new(own, 2).decisive == {Vector2i(0, 3): -1}
	return spared and hunted and threat and away

# A tile that ends the battle outweighs everything else: taken when it wins,
# avoided when it loses.
func test_cpu_takes_a_winning_tile() -> bool:
	var s := fight({"lose":[{"type":"reach","tiles":[[4,1]],"side":1}]})
	var session := Session.new(s)
	var actor: Unit = null
	for i: int in 20:
		session.advance()
		actor = session.actor
		if actor.side == 1:
			break
		session.submit({"actor":actor.serial, "kind":"wait", "dest":actor.pos})
	var cmd := CPU.choose(s, actor.serial)
	var own := fight({"lose":[{"type":"reach","tiles":[[0,3]],"unit":"escort"}]}, [ESCORT])
	return cmd.dest == Vector2i(4, 1) and Scoring.new(own, 2).decisive == {Vector2i(0, 3): -1} \
		and Scoring.new(own, 2).position(Vector2i(0, 3), 0) < -100000 and Scoring.new(battle(), 0).decisive.is_empty()

# A reach condition counts for whoever arrives, whichever list it is in.
func test_cpu_reads_reach_by_who_arrives() -> bool:
	# A trap: any of our units on [1, 3] loses, so side 0 keeps off it.
	var trap := fight({"lose":[{"type":"reach","tiles":[[1,3]],"side":0}]})
	var ours := Scoring.new(trap, 0)
	var keeps_off: bool = ours.decisive == {Vector2i(1, 3): -1} and Vector2i(1, 3) not in ours.goals
	# The same for side 1 when its arrival would make side 0 win.
	var gift := fight({"win":[{"type":"reach","tiles":[[4,1]],"side":1}]})
	var theirs := Scoring.new(gift, 1)
	var gives_none: bool = theirs.decisive == {Vector2i(4, 1): -1} and Vector2i(4, 1) not in Scoring.new(gift, 0).goals
	# Any enemy reaching the tiles loses: side 0 hunts every enemy unit.
	var raid := fight({"lose":[{"type":"reach","tiles":[[1,3]],"side":1}]}, [GATE])
	var hunter := Scoring.new(raid, 0)
	var hunts: bool = hunter.marked.has(1) and hunter.marked.has(2) and Vector2i(1, 3) in hunter.goals \
		and Scoring.new(raid, 1).decisive == {Vector2i(1, 3): 1}
	return keeps_off and gives_none and hunts

# Unit ids stay unique across placements and third-party members, as setup needs.
func test_unit_ids_are_checked() -> bool:
	var member := func(id: String) -> Array: return [{"allied_with":0, "units":[{"creature":"earth_1","x":2,"y":3,"id":id}]}]
	var clash := Board.ids_error([ESCORT], member.call("escort"))
	var reserved := Board.ids_error([], member.call("hero"))
	var master := Board.ids_error([{"side":1,"creature":"earth_1","x":3,"y":3,"id":"master_01"}], [])
	var fine := Board.ids_error([ESCORT, GATE], member.call("villagers"))
	return clash.contains("escort") and reserved.contains("hero") and master.contains("master_01") and fine.is_empty()

# A map's objectives that are no object are reported, though Board.read drops them.
func test_map_objectives_as_written() -> bool:
	var path := "user://objectives_test_map.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"objectives":[{"type":"survive_until","minutes":60}]}))
	file.close()
	var listed: Array = Campaign.map_objectives(path)
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"objectives":null}))
	file.close()
	var empty: Array = Campaign.map_objectives(path)
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"width":1}))
	file.close()
	var none: Array = Campaign.map_objectives(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return listed.size() == 1 and Objectives.error(listed[0], board({})).contains("must be an object") \
		and empty == [null] and Objectives.error(empty[0], board({})).contains("must be an object") and none.is_empty()

# A member with no free tile never arrives; objectives still find the others by id.
func test_a_member_left_out_is_not_mistaken() -> bool:
	var late := {"allied_with":0, "arrive_after":600, "units":[
		{"creature":"fire_1","x":0,"y":3,"id":"cart"},{"creature":"earth_1","x":3,"y":2,"id":"guard"}]}
	var s := fight({"lose":[{"type":"unit_dead","unit":"guard"}]}, [], [late])
	# Fill every tile a fire creature stands on, so only the guard finds room.
	for y: int in s.board.size.y:
		for x: int in s.board.size.x:
			var p := Vector2i(x, y)
			if s.at(p) == null and M.cost(s.board.tile(p), B.creatures["fire_1"], true) >= 0:
				s.create(1, "earth_1", p)
	var events: Array = []
	s.arrive(0, events)
	var guard: Unit = Objectives.unit_for(s, "guard")
	var ok: bool = Objectives.unit_for(s, "cart") == null and guard != null and guard.id == "earth_1" and guard.pos == Vector2i(3, 2)
	# The id survives a save.
	var copy := Snapshot.decode(Snapshot.encode(s))
	return ok and copy != null and Objectives.unit_for(copy, "guard").serial == guard.serial

func test_stages_replace_the_map_objectives() -> bool:
	var original := Campaign.stages
	var stage: Dictionary = original[0].duplicate(true)
	stage.objectives = {"win":[{"type":"survive_until","minutes":180,"text":{"zh":"撐到天黑","en":"Hold until dusk"}}]}
	Campaign.stages = [stage]
	var story := Campaign.new()
	var map := story.stage_board(0)
	var valid := Campaign.validation_error()
	stage.objectives = {"win":[{"type":"unit_dead","unit":"nobody"}]}
	var invalid := Campaign.validation_error()
	stage.objectives = {"win":[{"type":"survive_until","minutes":60,"text":{"zh":"只有中文"}}]}
	var untranslated := Campaign.validation_error()
	# Objectives that are no object are reported, not crashed on.
	var shapes: Array = []
	for value: Variant in ["hold the bridge", null, 3]:
		stage.objectives = value
		shapes.append(Campaign.validation_error())
	Campaign.stages = original
	return map.objectives.win[0].minutes == 180 and valid.is_empty() and invalid.contains("unknown unit") \
		and untranslated.contains("zh and en") and shapes.all(func(e: String) -> bool: return e.contains("must be an object"))

func test_objective_text() -> bool:
	var ui := Battle.new()
	ui.lang = "en"
	ui.state = fight({"win":[{"type":"survive_until","minutes":120}],
		"lose":[{"type":"reach","tiles":[[4,3]],"side":1},{"type":"unit_dead","unit":"gate","text":{"zh":"守門者倒下","en":"The gatekeeper falls"}}]}, [GATE])
	var lines := ui.objective_lines()
	var start: int = ui.state.board.start_time + 120
	var time := "%02d:%02d" % [start / 60 % 24, start % 60]
	var ok: bool = lines.size() == 3 and lines[0].text == "Victory · Time reaches " + time \
		and lines[1].text == "Defeat · Any enemy unit reaches the marked tiles" and lines[2].text == "Defeat · The gatekeeper falls" \
		and ui.objective_at(Vector2i(4, 3)) == lines[1].text and ui.objective_at(Vector2i(0, 0)).is_empty()
	ui.free()
	return ok
