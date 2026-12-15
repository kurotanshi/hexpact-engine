extends "fixture.gd"

func test_hex() -> bool:
	for p: Vector2i in [Vector2i.ZERO, Vector2i(4, 3)]:
		for i: int in 6:
			var q: Vector2i = H.neighbor(p, i)
			assert(H.distance(p, q) == 1 and H.direction(p, q) == i)
			assert(H.neighbor(q, (i + 3) % 6) == p)
	assert(H.direction(Vector2i(1, 0), Vector2i(1, 2)) == 4)
	assert(H.sample(Vector2i(1, 0), Vector2i(1, 2), 1, 2) == Vector2i(0, 1))
	assert(H.sample(Vector2i(0, 0), Vector2i(1, 1), 1, 2) == Vector2i(1, 0))
	return H.distance(Vector2i.ZERO, Vector2i(4, 3)) == 6

func test_terrain_matrix() -> bool:
	var profiles: Array = ["earth_3", "earth_1", "water_3", "water_1", "sky_1"]
	var costs: Array = [[1,1,-1,2,1],[2,2,-1,3,1],[2,2,-1,3,1],[-1,2,1,1,-1],
		[2,2,-1,3,1],[3,3,-1,3,1],[1,1,-1,2,1],[-1,2,1,1,-1],[-1,3,1,1,-1],
		[-1,3,1,1,-1],[-1,-1,-1,-1,-1],[-1,-1,-1,-1,-1],[1,1,-1,2,1],
		[1,1,-1,2,1],[1,1,-1,2,1],[1,1,-1,2,1],[-1,-1,-1,-1,-1]]
	for tile: int in 17:
		for i: int in 5:
			var profile: Dictionary = B.creatures[profiles[i]]
			assert(M.cost(tile, profile, true) == costs[tile][i])
			var transit: int = 1 if i == 4 and tile != 16 else costs[tile][i]
			assert(M.cost(tile, profile, false) == transit)
	for tile: int in [3, 7, 8, 9]:
		assert(M.cost(tile, B.creatures.fire_6, false) == -1)
	return true

func test_routes() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	var stops: Dictionary = M.routes(s, u).stops
	assert(stops[u.pos] == 0 and stops[Vector2i(2, 1)] == 4)
	assert(stops[Vector2i(3, 1)] == 5 and not stops.has(Vector2i(4, 1)))
	assert(not stops.has(Vector2i(2, 0)) and not stops.has(Vector2i(3, 3)))
	var blocker: Unit = s.create(0, "earth_1", Vector2i(1, 1))
	assert(not M.routes(s, u).stops.has(blocker.pos))
	blocker.change_hp(-10, [])
	assert(M.routes(s, u).stops[blocker.pos] == 1)
	var flyer: Unit = s.create(1, "sky_1", Vector2i(2, 1))
	var occupied: Unit = s.create(0, "earth_1", Vector2i(3, 1))
	stops = M.routes(s, flyer).stops
	assert(not stops.has(occupied.pos) and stops[Vector2i(4, 1)] == 2)
	assert(stops.has(Vector2i(3, 3)) and not stops.has(Vector2i(3, 2)))
	u.pos = Vector2i(2, 3)
	return not M.routes(s, u).stops.has(Vector2i(3, 3))

func test_water() -> bool:
	var s: State = battle()
	var p: Vector2i = Vector2i(2, 2)
	s.units[1].pos = p
	assert(A.cast(s, 0, "spell_rise").ok and s.mp[0] == 28)
	assert(s.board.tile(p) == 7 and s.board.elevation(p) == 1)
	assert(s.board.tile(Vector2i(5, 2)) == 9 and s.board.elevation(Vector2i(5, 2)) == 0)
	assert(s.board.tile(Vector2i(1, 2)) == 3 and s.at(p).alive())
	assert(A.cast(s, 1, "spell_rise").ok and s.board.remaining == 240)
	T.advance(s, 100, [])
	assert(s.board.remaining == 140)
	assert(A.cast(s, 0, "spell_ebb").ok and s.board.remaining == 120)
	assert(s.board.tile(p) == 6 and s.board.elevation(Vector2i(3, 2)) == -1)
	T.advance(s, 120, [])
	return s.board.remaining == 0 and s.board.offset == 0 and s.board.tile(Vector2i(3, 2)) == 7

func test_crystal_and_poison() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	u.hp = 6
	assert(s.board.owners[u.pos] == 0)
	assert(A.move(s, 0, Vector2i(3, 1)).ok)
	assert(s.board.owners.values().count(0) == 2 and u.hp == 7 and u.facing == 3)
	activate(s, u)
	assert(A.move(s, 0, Vector2i(2, 1), 4).ok and u.hp == 4 and u.facing == 4)
	assert(s.board.owners.values().count(0) == 2)
	activate(s, u)
	assert(A.wait(s, 0).ok and u.hp == 1 and u.facing == 4)
	activate(s, u)
	return A.wait(s, 0).ok and s.winner == 1 and not A.wait(s, 1).ok

func test_periods_and_growth_stats() -> bool:
	var s: State = battle()
	var day: Unit = s.create(0, "earth_5", Vector2i.ZERO)
	var night: Unit = s.create(1, "earth_6", Vector2i.ONE)
	for hour: int in 25:
		s.clock = hour * 60
		var period: int = [2,0,1,1,0,2,2][hour / 4]
		assert(s.period() == period)
		for key: String in ["attack","defense","magic","resistance"]:
			assert(day.stat(key, period) == day.stat(key) + [0,2,-2][period])
			assert(night.stat(key, period) == night.stat(key) + [0,-2,2][period])
		assert(day.stat("speed", period) == 10 and day.stat("move", period) == 7)
	s.fixed_period = 1
	return s.period() == 1 and s.units[0].stat("magic", 1) == 5

func test_classes() -> bool:
	assert(B.adjustment(-1) == -1 and B.adjustment(40) == -1 and B.adjustment(39) == 39)
	assert(B.adjustment(0, false) == 0 and B.adjustment(7, false) == 0)
	assert(B.adjustment(29, false) == 17 and B.adjustment(58, false) == 39)
	assert(B.adjustment(59, false) == -1)
	var map: Board = battle().board
	var ranges := {"class_05":4,"class_06":6,"class_07":4,"class_08":5}
	for id: String in B.classes:
		var s: State = State.new()
		assert(s.setup(map, 0, [{"id":id,"adjustment":58,"direct":false},{"id":"class_00"}]))
		assert(s.units[0].basic().id == B.classes[id].type_code)
		if ranges.has(id):
			assert(s.units[0].basic().range == ranges[id])
		assert(s.mp[0] == B.classes[id].adjustments[39].max_mp)
	return not State.new().setup(map, 0, [{"id":"class_00","adjustment":40},{"id":"class_00"}])

func test_zoc_entry() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	s.units[1].pos = Vector2i(2, 2)
	var marked: Dictionary = {}
	var routes: Dictionary = M.routes(s, u, marked)
	var entry := Vector2i(1, 1)
	assert(routes.stops[entry] == 1 and routes.previous[entry] == u.pos)
	assert(marked.has(entry) and not marked.has(u.pos))
	return not routes.stops.has(Vector2i(2, 1))

func test_zoc_departure() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	u.pos = Vector2i(1, 1)
	s.create(1, "earth_1", Vector2i(2, 2))
	var marked: Dictionary = {}
	var routes: Dictionary = M.routes(s, u, marked)
	assert(not marked.has(u.pos) and routes.stops[Vector2i.ZERO] == 2)
	assert(routes.stops[Vector2i(2, 1)] == 3 and marked.has(Vector2i(2, 1)))
	return not routes.stops.has(Vector2i(3, 1))

func test_zoc_flight() -> bool:
	var s: State = battle()
	s.units[0].pos = Vector2i.ZERO
	s.units[1].pos = Vector2i(2, 2)
	var flyer: Unit = s.create(0, "sky_1", Vector2i(0, 1))
	var marked: Dictionary = {}
	var routes: Dictionary = M.routes(s, flyer, marked)
	return routes.stops[Vector2i(3, 1)] == 3 and marked.is_empty()

func test_zoc_allies_and_dead() -> bool:
	var s: State = battle()
	var guard: Unit = s.create(1, "earth_1", Vector2i(2, 2))
	var dest := Vector2i(3, 1)
	assert(not M.routes(s, s.units[0]).stops.has(dest))
	guard.change_hp(-10, [])
	assert(M.routes(s, s.units[0]).stops[dest] == 5)
	s.create(0, "earth_1", guard.pos)
	return M.routes(s, s.units[0]).stops[dest] == 5
