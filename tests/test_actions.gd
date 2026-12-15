extends "fixture.gd"

func test_summon() -> bool:
	var s: State = battle()
	var p: Vector2i = Vector2i(3, 1)
	assert(s.created == [1,1])
	assert(A.summon(s, 0, "earth_1", p, Vector2i(2, 1)).ok)
	assert(s.created == [2,1] and s.mp[0] == 44 and s.board.owners[p] == 1)
	var u: Unit = s.at(p)
	assert(u.hp == 10 and u.level == 1 and u.sat == 0 and u.wait == 37)
	assert(u.serial == 2 and u.side == 0 and u.facing == 3)
	assert(s.units[0].hp == 7 and s.units[0].wait == 82)
	activate(s, u)
	assert(A.wait(s, 2).ok and s.board.owners[p] == 0)
	s.units[0].pos = Vector2i(0, 1)
	activate(s, s.units[0])
	for i: int in 23:
		s.mp[0] = 60
		assert(A.summon(s, 0, "earth_1", Vector2i.ONE).ok)
		s.at(Vector2i.ONE).change_hp(-10, [])
		activate(s, s.units[0])
	assert(s.created == [25,1])
	s.mp[0] = 15
	assert(not A.summon(s, 0, "earth_1", Vector2i.ONE).ok)
	s.mp[0] = 60
	s.units[0].species = ["earth_1"]
	var found: bool = false
	for cmd: Dictionary in A.legal_actions(s, 0):
		if cmd.kind == "summon" and cmd.dest == s.units[0].pos and cmd.target == Vector2i.ONE:
			assert(A.apply(s, cmd).ok)
			found = true
			break
	assert(found and s.created == [26,1] and s.mp[0] == 44)
	activate(s, s.units[0])
	var wounded: Unit = s.at(Vector2i.ONE)
	wounded.hp = 1
	assert(A.dismiss(s, 0, wounded.serial).ok and not wounded.alive())
	assert(s.mp[0] == 44 and T.ready(s) == s.units[0])
	assert(A.summon(s, 0, "earth_1", Vector2i.ONE).ok and s.created == [27,1])
	var replacement: Unit = s.at(Vector2i.ONE)
	assert(replacement.serial != wounded.serial and replacement.hp == 10)
	assert(s.mp[0] == 28 and replacement.wait == 37)
	activate(s, s.units[0])
	return s.winner == State.ONGOING and A.wait(s, 0).ok

func test_invalid_commands_are_atomic() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	u.skills.erase("spell_bind")
	u.species.erase("earth_1")
	var ally: Unit = s.create(0, "earth_1", Vector2i.ONE)
	var before: Array = snapshot(s)
	var p: Vector2i = Vector2i(0, 2)
	var failures: Array = [
		A.apply(s, {}), A.apply(s, {"actor":0,"kind":"bad"}), A.wait(s, 1),
		A.wait(s, 0, 6), A.move(s, 0, u.pos), A.move(s, 0, ally.pos),
		A.move(s, 0, Vector2i(-1, 0)), A.attack(s, 0, ally.pos, p),
		A.attack(s, 0, s.units[1].pos, p), A.attack(s, 0, Vector2i.ZERO),
		A.cast(s, 0, "spell_rise", p), A.cast(s, 0, "spell_burst", u.pos),
		A.cast(s, 0, "spell_cleanse", s.units[1].pos), A.cast(s, 0, "unknown", p),
		A.cast(s, 0, "spell_bind", p), A.cast(s, 0, "skill_sky_2", p),
		A.summon(s, 0, "earth_1", p), A.summon(s, 0, "earth_6", p),
		A.summon(s, 0, "water_3", p), A.summon(s, 0, "sky_1", ally.pos),
		A.summon(s, 0, "sky_1", Vector2i(3, 1)), A.summon(s, 0, "unknown", p),
		A.summon(s, 0, "sky_1", Vector2i(-1, 1))]
	for result: Dictionary in failures:
		assert(not result.ok and result.events.is_empty())
	assert(snapshot(s) == before)
	u.pos = Vector2i(2, 3)
	assert(not A.summon(s, 0, "sky_1", Vector2i(3, 3)).ok)
	s.mp[0] = 7
	before = snapshot(s)
	assert(not A.cast(s, 0, "spell_cleanse", u.pos).ok and snapshot(s) == before)
	activate(s, ally)
	return not A.summon(s, ally.serial, "earth_1", p).ok

func test_attack_and_victory() -> bool:
	var s: State = battle()
	var u: Unit = s.create(0, "earth_1", Vector2i.ONE)
	var enemy: Unit = s.units[1]
	enemy.pos = Vector2i(4, 1)
	enemy.hp = 1
	activate(s, u)
	var result: Dictionary = A.attack(s, u.serial, enemy.pos, Vector2i(3, 1))
	assert(result.ok and u.facing == H.direction(u.pos, enemy.pos))
	assert(u.sat == 6 and u.wait == 69 and enemy.hp == 0)
	assert(result.events.back() == {"type":"end","winner":0})
	return s.winner == 0 and A.legal_actions(s, u.serial).is_empty()

func test_line_and_other_skills() -> bool:
	for id: String in ["fire_5","water_2","sky_4"]:
		var s: State = battle()
		var u: Unit = s.create(0, id, Vector2i.ONE)
		var v: Unit = s.create(1, "earth_1", Vector2i(3, 1))
		var blocker: Unit = s.create(1, "earth_1", Vector2i(2, 1))
		activate(s, u)
		if id != "sky_4":
			assert(not A.cast(s, u.serial, u.skills[0], v.pos).ok)
			blocker.change_hp(-10, [])
		assert(A.cast(s, u.serial, u.skills[0], v.pos).ok)
		assert(v.hp < 10 and s.mp[0] == 60 - B.spells[u.skills[0]].mp)
	return true

func test_clone_and_enumeration() -> bool:
	var s: State = battle()
	s.units[1].pos = Vector2i(4, 1)
	s.units[0].species = ["earth_1"]
	var before: Array = snapshot(s)
	assert(A.legal_actions(s, 1).is_empty())
	var commands: Array = A.legal_actions(s, 0)
	assert(commands == A.legal_actions(s, 0))
	var kinds: Dictionary = {}
	for cmd: Dictionary in commands:
		kinds[cmd.kind] = true
		var copy: State = s.clone()
		assert(A.apply(copy, cmd).ok)
		copy.units[0].skills.clear()
		copy.units[0].species.clear()
		assert(copy.roll() == 41)
	assert(kinds.size() == 5 and snapshot(s) == before)
	for id: String in ["earth_4","fire_4","water_5"]:
		s = battle()
		var u: Unit = s.create(0, id, Vector2i.ONE)
		activate(s, u)
		var found: bool = false
		for cmd: Dictionary in A.legal_actions(s, u.serial):
			assert(A.apply(s.clone(), cmd).ok)
			if cmd.kind == "cast":
				found = true
		assert(found)
	return true

func replay(commands: Array) -> Array:
	var s: State = battle()
	var log: Array = []
	for cmd: Dictionary in commands:
		var u: Unit = T.advance_to_turn(s, log)
		assert(u.serial == cmd.actor)
		var result: Dictionary = A.apply(s, cmd)
		assert(result.ok)
		log.append_array(result.events)
	assert(s.clock > 540 and s.mp[0] < 60)
	return [snapshot(s), log]

func test_replay() -> bool:
	var commands: Array = [
		{"actor":0,"kind":"summon","id":"earth_1","target":Vector2i.ONE},
		{"actor":1,"kind":"cast","id":"spell_rise"},
		{"actor":2,"kind":"move","dest":Vector2i(3, 1)},
		{"actor":0,"kind":"cast","id":"spell_burst","target":Vector2i(5, 1),"dest":Vector2i(2, 1)},
		{"actor":1,"kind":"attack","target":Vector2i(3, 1),"dest":Vector2i(4, 1)},
		{"actor":2,"kind":"attack","target":Vector2i(4, 1)}]
	var first: Array = replay(commands)
	return first.size() == 2 and first == replay(commands)

func test_setup_and_rng() -> bool:
	var s: State = battle()
	assert(A.summon(s, 0, "earth_1", Vector2i.ONE).ok)
	assert(s.roll() == 41)
	var copy: State = s.clone()
	assert(copy.roll() == 18467 and copy.rng != s.rng and s.roll() == 18467)
	var players: Array = [{"id":"class_00","skills":[],"species":[]},{"id":"class_01"}]
	assert(s.setup(s.board, 1, players))
	assert(s.units.size() == 2 and s.created == [1,1] and s.mp == [60,60])
	assert(s.board.terrain.is_read_only() and s.board.heights[0].is_read_only())
	assert(not A.summon(s, 0, "earth_1", Vector2i.ONE).ok)
	return not A.cast(s, 0, "spell_renew").ok and s.roll() == 41

func test_vacated_tile_and_status_swap() -> bool:
	var s: State = battle()
	var origin: Vector2i = s.units[0].pos
	assert(A.summon(s, 0, "earth_1", origin, Vector2i.ONE).ok)
	var u: Unit = s.at(origin)
	assert(u.serial == 2)
	u.flags |= 0x81
	u.remaining = 100
	var ice: Unit = s.create(1, "water_4", Vector2i(0, 2))
	s.fixed_period = 0
	assert(S.status(s, ice, u, B.actions[26], []) == 0)
	assert(u.remaining == 100 and u.flags == 0x4084)
	s.fixed_period = 1
	assert(S.status(s, ice, u, B.actions[26], []) == 2)
	assert(u.remaining == 120 and u.wait == 37)
	T.advance(s, 125, [])
	return u.remaining == 0 and u.wait == 32 and u.flags == 0x4080
