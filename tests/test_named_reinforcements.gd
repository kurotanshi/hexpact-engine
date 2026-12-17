extends "fixture.gd"

# Named reinforcements (#62): third-party units that stand for a character,
# with several skills, played by the allied player when the map says so.

const Session = preload("../core/battle_session.gd")
const Campaign = preload("../game/campaign.gd")
const Triggers = preload("../game/battle/dialogue_triggers.gd")
const SKILLS := ["skill_earth_4","skill_fire_4","skill_sky_1"]
const OFFICER := "officer_test"

# A temporary named creature, removed again by drop_officer().
func add_officer(id: String = OFFICER) -> void:
	var row: Dictionary = B.creatures["earth_4"].duplicate(true)
	row.erase("skill")
	row.id = id
	row.named = true
	row.skills = SKILLS.duplicate()
	B.creatures[id] = row

func drop_officer(id: String = OFFICER) -> void:
	B.creatures.erase(id)

func with_parties(parties: Array) -> State:
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	map.parties = parties
	var s: State = State.new()
	assert(s.setup(map, 1, [{"id":"class_00"}, {"id":"class_01"}]), s.setup_error)
	return s

func guard(x: int = 1, y: int = 3, extra: Dictionary = {}) -> Dictionary:
	var entry := {"allied_with":0, "controlled":true, "color":"side",
		"units":[{"creature":OFFICER, "as":"master_05", "x":x, "y":y}]}
	entry.merge(extra, true)
	return entry

func test_creature_skill_lists_are_checked() -> bool:
	var tables := {"spells":B.spells, "basics":B.basics, "classes":B.classes}
	var row: Dictionary = B.creatures["earth_4"].duplicate(true)
	row.erase("skill")
	row.skills = SKILLS.duplicate()
	assert(B.creature_error(row, tables).is_empty(), B.creature_error(row, tables))
	assert(B.creature_skills(row) == SKILLS and B.creature_skills(B.creatures["earth_4"]) == ["skill_earth_4"])
	assert(B.creature_skills(B.creatures["earth_1"]).is_empty())
	for skills: Variant in [[], SKILLS + ["skill_sky_2"], ["skill_fire_4", "skill_fire_4"], ["nothing"], "skill_fire_4"]:
		row.skills = skills
		assert(not B.creature_error(row, tables).is_empty(), str(skills))
	row.skills = SKILLS.duplicate()
	row.skill = "skill_earth_4"
	assert(not B.creature_error(row, tables).is_empty())
	row.erase("skill")
	row.named = "yes"
	return not B.creature_error(row, tables).is_empty()

func test_named_creatures_are_never_recruited() -> bool:
	add_officer()
	assert(OFFICER not in B.recruitable() and "earth_1" in B.recruitable())
	assert(not B.roster_error([OFFICER]).is_empty() and B.roster_error(["earth_1"]).is_empty())
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	var free: State = State.new()
	assert(free.setup_skirmish(map, 1, "class_00", "class_01"))
	var recruited: bool = OFFICER in free.units[0].species or OFFICER in free.units[1].species
	# Campaign rosters refuse the named kind too.
	var saved := Campaign.stages
	var stage: Dictionary = saved[0].duplicate(true)
	stage.player_creatures = ["earth_1", OFFICER]
	Campaign.stages = [stage]
	var problem := Campaign.validation_error()
	Campaign.stages = saved
	drop_officer()
	return not recruited and problem.contains("player_creatures")

func test_named_ally_casts_every_skill_for_free_and_never_levels() -> bool:
	add_officer()
	var s := with_parties([guard()])
	var officer: Unit = s.units[2]
	var foe := s.create(1, "earth_1", Vector2i(2, 3))
	assert(officer.skills == SKILLS and s.camp(2) == 0)
	for id: String in SKILLS:
		assert(A.configured(officer, id) and s.price(2, B.spells[id]) == 0)
	activate(s, officer)
	var casts := {}
	for cmd: Dictionary in A.legal_actions(s, officer.serial, {officer.pos:0}):
		if cmd.kind == "cast":
			casts[cmd.id] = cmd.target
	assert(casts.has("skill_fire_4") and casts.has("skill_earth_4"), str(casts))
	var before: int = s.mp[0]
	var health: int = foe.hp
	var result := A.cast(s, officer.serial, "skill_fire_4", casts.skill_fire_4)
	assert(result.ok and s.mp[0] == before and s.mp[2] == 0 and foe.hp < health)
	var events: Array = []
	G.award(officer, 500, events)
	drop_officer()
	return officer.level == 1 and officer.sat == 0 and events.is_empty()

func test_controlled_teams_capture_for_their_ally() -> bool:
	add_officer()
	var crystal := Vector2i(3, 1)
	var s := with_parties([guard(crystal.x, crystal.y)])
	assert(s.teams[0].captures and s.teams[0].controlled and s.claimant(2) == 0)
	var owner: int = s.board.owners[crystal]
	# Without "controlled" the old default stays: no captures, no key.
	var plain := with_parties([{"allied_with":0, "units":[{"creature":"earth_1", "x":1, "y":3}]}])
	var refused := {"allied_with":0, "controlled":true, "captures":false, "units":[{"creature":"earth_1", "x":1, "y":3}]}
	var held := with_parties([refused])
	drop_officer()
	return owner == 0 and not plain.teams[0].captures and not plain.teams[0].has("controlled") and held.claimant(2) == State.NO_CLAIM

func test_invalid_named_teams_are_rejected() -> bool:
	add_officer()
	var bad := [
		guard(1, 3, {"allied_with":1}),
		guard(1, 3, {"allied_with":null, "color":""}),
		guard(1, 3, {"controlled":"yes"}),
		{"allied_with":null, "color":"side", "units":[{"creature":"earth_1", "x":1, "y":3}]},
		{"allied_with":0, "units":[{"creature":"earth_1", "x":1, "y":3, "as":"nobody"}]}]
	for entry: Dictionary in bad:
		var map: Board = Board.new()
		map.read("res://tests/maps/small.json")
		map.parties = [entry]
		var s: State = State.new()
		if s.setup(map, 1, [{"id":"class_00"}, {"id":"class_01"}]) or s.setup_error.is_empty():
			printerr("accepted ", entry)
			drop_officer()
			return false
	drop_officer()
	return true

func test_stage_checks_named_characters() -> bool:
	var size := Vector2i(6, 4)
	var stage := {"id":"ford", "opponent_id":"master_01"}
	for i: int in 7:
		add_officer("officer_%d" % i)
	var person := func(i: int, who: String = "") -> Dictionary:
		var member := {"creature":"officer_%d" % i, "x":i % 6, "y":3}
		if not who.is_empty():
			member.as = who
		return member
	var ok := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[person.call(0, "master_05"), person.call(1, "master_06")]},
		{"allied_with":1, "arrive_after":30, "units":[person.call(2, "master_07")]}], size)
	assert(ok.is_empty(), ok)
	var repeated := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[person.call(0, "master_05")]},
		{"allied_with":1, "units":[person.call(1, "master_05")]}], size)
	var hero := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[person.call(0, "master_00")]}], size)
	var opponent := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[person.call(0, "master_01")]}], size)
	var same_kind := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[person.call(0)]},
		{"allied_with":0, "arrive_after":60, "units":[person.call(0)]}], size)
	var crowd: Array = []
	for i: int in 6:
		crowd.append(person.call(i, "master_%02d" % (5 + i)))
	# Late arrivals count toward the limit of five a side.
	var too_many := Campaign.named_teams_error(stage, [{"allied_with":0, "units":crowd.slice(0, 3)},
		{"allied_with":0, "arrive_after":90, "units":crowd.slice(3)}], size)
	var generic := Campaign.named_teams_error(stage, [{"allied_with":0, "units":[{"creature":"earth_1", "x":1, "y":3, "as":"master_05"}]}], size)
	var guest := Campaign.named_teams_error({"id":"ford", "opponent_id":"master_01", "player_master":"master_05"},
		[{"allied_with":0, "units":[person.call(0, "master_05")]}], size)
	var uncontrolled := Campaign.named_teams_error(stage, [{"allied_with":1, "controlled":true, "units":[person.call(0)]}], size)
	for i: int in 7:
		drop_officer("officer_%d" % i)
	for problem: String in [repeated, hero, opponent, same_kind, too_many, generic, guest, uncontrolled]:
		if problem.is_empty():
			return false
	return too_many.contains("5") and Campaign.NAMED_LIMIT == 5

func test_named_dialogue_triggers_follow_the_character() -> bool:
	add_officer()
	var s := with_parties([guard()])
	var officer: Unit = s.units[2]
	var triggers := Triggers.new({0:{"id":"master_00"}, 1:{"id":"master_01"}})
	assert("master_05" in triggers.present(s.board) and Triggers.character(s, officer) == "master_05")
	var hurt := {"type":"master_hp", "target":"master_05", "at_most":5}
	var fallen := {"type":"death", "target":"master_05"}
	assert(triggers.valid_condition(hurt, s.board) and triggers.valid_condition(fallen, s.board))
	assert(triggers.master_for(s, "master_05") == officer)
	assert(triggers.subject(s, officer, hurt, []) == Grid.NONE)
	officer.hp = 4
	var low := triggers.subject(s, officer, hurt, [])
	officer.hp = 0
	var death := triggers.subject(s, officer, fallen, [{"type":"death", "unit":officer.serial}])
	drop_officer()
	return low == officer.pos and death == officer.pos

const Grid = preload("../game/battle/grid.gd")

func test_battle_screen_lets_the_ally_play_its_named_unit() -> bool:
	add_officer()
	const Battle = preload("../game/battle/battle.gd")
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var hostile := {"allied_with":null, "color":"", "units":[{"creature":"water_1", "x":4, "y":3}]}
	var s := with_parties([guard(), hostile])
	activate(s, s.units[2])
	assert(ui.setup())
	ui.state = s
	ui.session = Session.new(s)
	ui.field.load_board(s, ui.names, true)
	ui.begin()
	assert(ui.actor.serial == 2 and not ui.by_cpu(2) and ui.by_cpu(3) and ui.phase != Battle.Phase.PLAY)
	ui.cpu[0] = true
	assert(ui.by_cpu(2))
	ui.cpu[0] = false
	# The unit carries the character's name and portrait, and lists its skills.
	assert(ui.unit_name(s.units[2]) == Campaign.masters.master_05.name[ui.lang] and ui.character(s.units[2]) == "master_05")
	ui.select_cell(s.units[2].pos)
	assert(ui.phase == Battle.Phase.ACTION, str(ui.phase))
	ui.action(2)
	assert(ui.phase == Battle.Phase.SPELL, str(ui.phase))
	assert(ui.title_for({"kind":"cast", "id":"skill_fire_4"}) == ui.spells.skill_fire_4.name[ui.lang])
	assert(ui.hud.spell_info(B.spells["skill_fire_4"], 2).begins_with("0"))
	var Style = Battle.Style
	assert(Style.side(2) == Style.side(0) and Style.side_key(2) == "a" and Style.side(2, false) == Style.side(0, false))
	assert(Style.side(3) == Style.c("third") and Style.side_key(3) == "third")
	# #64: the ally's label, no upkeep and no experience for the named unit.
	assert(ui.side_label(2) == ui.side_label(0) and ui.side_label(3) == ui.term("third_party"))
	assert(ui.with_side(2, "x") == ui.with_side(0, "x"))
	assert(ui.hud.upkeep_of(s.units[2]) == 0 and ui.hud.upkeep_of(s.units[3]) == 0)
	var level: String = ui.hud.level_text(s.units[2])
	assert(not level.contains(ui.term("experience")) and ui.hud.level_text(s.units[3]).contains(ui.term("experience")))
	ui.free()
	drop_officer()
	return true

func test_third_color_named_unit_keeps_its_color_and_label() -> bool:
	add_officer()
	const Battle = preload("../game/battle/battle.gd")
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var s := with_parties([guard(1, 3, {"color":"#3fa7d6"})])
	assert(ui.setup())
	ui.state = s
	ui.session = Session.new(s)
	ui.field.load_board(s, ui.names, true)
	var Style = Battle.Style
	var ok: bool = Style.c(Style.side_key(2)) == Color("#3fa7d6") and Style.side(2) == Color("#3fa7d6")
	ok = ok and ui.side_label(2) == ui.term("third_party") and ui.hud.upkeep_of(s.units[2]) == 0
	ok = ok and s.units[0].upkeep() == 0 and Style.side_key(0) == "a" and Style.side_key(1) == "b"
	ui.free()
	drop_officer()
	return ok
