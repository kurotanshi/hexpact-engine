extends "fixture.gd"

func test_delays() -> bool:
	assert(T.delay("wait", false, 10) == 30 and T.delay("move", true, 10) == 45)
	assert(T.delay("attack", false, 10) == 60 and T.delay("attack", true, 10) == 75)
	for kind: String in ["cast", "summon"]:
		assert(T.delay(kind, false, 10) == 75 and T.delay(kind, true, 10) == 90)
	return T.delay("wait", false, 11) == 28

func test_tie_and_expiry() -> bool:
	var s: State = battle()
	assert(T.ready(s).serial == 0 and s.clock == 480)
	s.clock = 1190
	var u: Unit = s.units[0]
	u.wait = 5
	u.flags = 0x81
	u.remaining = 10
	s.units[1].wait = 15
	s.board.tide(1)
	s.board.remaining = 10
	var events: Array = []
	T.advance(s, 10, events)
	assert(events.map(func(e: Dictionary) -> String: return e.type) == ["clock","expiry","water","hour","hour","period"])
	assert(u.flags == 0x80 and u.wait == 5 and s.period() == 2 and T.ready(s) == null)
	assert(T.advance_to_turn(s, events) == u and s.clock == 1205)
	return A.wait(s, 0).ok and T.advance_to_turn(s, events).serial == 1 and s.clock == 1205

func test_hourly() -> bool:
	var s: State = battle()
	s.mp[0] = 0
	s.mp[1] = 0
	T.advance(s, 179, [])
	assert(s.mp[0] == 30 and s.mp[1] == s.units[1].stat("magic") * 6)
	T.advance(s, 181, [])
	assert(s.mp[0] == 60 and s.mp[1] == s.units[1].stat("max_mp"))
	for id: String in B.creatures:
		var u: Unit = s.create(0, id, Vector2i.ZERO)
		assert(u.upkeep() == B.creatures[id].upkeep)
		assert(u.basic().id == B.creatures[id].basic)
	return true

func test_arrears() -> bool:
	var s: State = battle()
	var a: Unit = s.create(0, "earth_1", Vector2i.ZERO)
	var b: Unit = s.create(0, "water_6", Vector2i.ONE)
	var c: Unit = s.create(0, "earth_6", Vector2i(2, 1))
	s.mp[0] = 8
	T.advance(s, 60, [])
	assert(a.alive() and s.mp[0] == 0)
	a.wait = 60
	b.wait = 65
	c.wait = 70
	s.units[0].wait = 80
	s.units[1].wait = 90
	assert(T.advance_to_turn(s, []) == c)
	assert(not a.alive() and not b.alive() and s.mp[0] == 5 and s.created[0] == 4)
	assert(s.at(a.pos) == null and a.flags & 0x8000)
	T.advance(s, 50, [])
	return s.mp[0] == 10 and s.winner == State.ONGOING
