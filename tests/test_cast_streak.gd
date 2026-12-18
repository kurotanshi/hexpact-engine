extends "res://tests/fixture.gd"

# #91: the CPU may not cast one spell on one target a sixth time in a row.
const CPU = preload("res://core/ai/cpu.gd")
const Save = preload("res://core/battle_save.gd")
const Replay = preload("res://core/battle_replay.gd")
const Session = preload("res://core/battle_session.gd")

func binder(streak: int) -> State:
	var s := battle()
	s.units[1].pos = Vector2i(3, 1)
	s.mp[1] = 200
	activate(s, s.units[1])
	var u := s.units[1]
	u.streak_spell = "spell_bind"
	u.streak_target = 0
	u.streak = streak
	return s

func test_streaks_count_casts_in_a_row() -> bool:
	var u := Unit.new()
	for i: int in 7:
		u.record_cast("cast", "spell_bind", 0)
	assert(u.streak == Unit.STREAK_LIMIT and u.worn_out("spell_bind", 0))
	assert(not u.worn_out("spell_bind", 2) and not u.worn_out("spell_ebb", 0) and not u.worn_out("spell_bind", Vector2i.ZERO))
	u.record_cast("cast", "spell_bind", Vector2i(0, 1))
	assert(u.streak == 1 and u.streak_target == Vector2i(0, 1))
	u.record_cast("cast", "spell_ebb", Vector2i(0, 1))
	assert(u.streak == 1 and u.streak_spell == "spell_ebb")
	u.record_cast("attack", "", 0)
	return u.streak == 0 and u.streak_spell.is_empty() and u.streak_target == null

func test_casting_records_the_target_unit() -> bool:
	var s := binder(0)
	assert(A.cast(s, 1, "spell_bind", Vector2i(0, 1)).ok)
	var u := s.units[1]
	assert(u.streak == 1 and u.streak_spell == "spell_bind" and u.streak_target == 0)
	activate(s, u)
	s.mp[1] = 200
	assert(A.cast(s, 1, "spell_bind", Vector2i(0, 1)).ok and u.streak == 2)
	activate(s, u)
	assert(A.wait(s, 1).ok)
	return u.streak == 0

func test_cpu_stops_after_five_in_a_row() -> bool:
	var bind := {"actor":1, "dest":Vector2i(3, 1), "target":Vector2i(0, 1), "kind":"cast", "id":"spell_bind"}
	var four := CPU.choose(binder(4), 1)
	var five := CPU.choose(binder(5), 1)
	four.erase("facing")
	five.erase("facing")
	# The same position chooses the bind until the fifth cast in a row.
	return four == bind and (five.kind != "cast" or five.id != "spell_bind" or five.target != Vector2i(0, 1))

func test_snapshots_keep_the_streak_out_of_the_hash() -> bool:
	var s := battle()
	var plain := battle()
	s.units[1].streak_spell = "spell_bind"
	s.units[1].streak_target = 0
	s.units[1].streak = 3
	var data := Save.encode(s)
	assert(data.units[1].streak == ["spell_bind", 0, 3] and not Save.encode(plain).units[1].has("streak"))
	s.units[1].streak_target = Vector2i(0, 1)
	var copy := Save.decode(JSON.parse_string(JSON.stringify(Save.encode(s))))
	assert(copy != null and copy.units[1].streak == 3 and copy.units[1].streak_target == Vector2i(0, 1))
	var broken := Save.encode(s)
	broken.units[1].streak = ["spell_bind", [0, 1], 6]
	assert(Save.decode(broken) == null)
	broken.units[1].streak = ["skill_sky_2", [0, 1], 2]
	assert(Save.decode(broken) == null)
	return Replay.state_hash(Session.new(s)) == Replay.state_hash(Session.new(plain))
