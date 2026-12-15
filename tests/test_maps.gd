extends "fixture.gd"

func test_map_clock() -> bool:
	var map := Board.new()
	map.read("res://tests/maps/clock.json")
	var s := battle()
	assert(s.board.start_time == 480 and s.board.day_cycle_hours == 24)
	assert(map.start_time == 39 and map.day_cycle_hours == 4 and map.lighting == "outdoor")
	var players: Array = [{"id":"class_00"}, {"id":"class_01"}]
	assert(s.setup(map, 1, players) and s.clock == 39 and s.period() == 2)
	var events: Array = []
	T.advance(s, 201, events)
	var changes: Array[int] = []
	var hours: int = 0
	var clock: int = 0
	for event: Dictionary in events:
		if event.type == "clock":
			clock = event.clock
		if event.type == "period":
			changes.append(clock)
			changes.append(event.period)
		if event.type == "hour":
			hours += 1
	assert(changes == [40,0,80,1,160,0,200,2] and hours == 8)
	for i: int in 3:
		map.lighting = ["indoor_dim","indoor_bright","indoor_dark"][i]
		assert(s.setup(map, 1, players))
		T.advance(s, 90, [])
		assert(s.clone().period() == i)
	return true

func test_stranded() -> bool:
	var s := battle()
	var walker := s.create(0, "earth_3", Vector2i(2,2))
	var swimmer := s.create(1, "water_3", Vector2i(3,2))
	s.board.tide(1)
	for hp: int in [7,4]:
		activate(s, walker)
		assert(A.wait(s, walker.serial).ok and walker.hp == hp)
	activate(s, walker)
	assert(A.move(s, walker.serial, Vector2i(2,3)).ok and walker.hp == 4)
	s.board.tide(-1)
	activate(s, swimmer)
	assert(A.wait(s, swimmer.serial).ok and swimmer.hp == 7)
	T.advance(s, 120, [])
	activate(s, swimmer)
	assert(A.wait(s, swimmer.serial).ok and swimmer.hp == 7)
	s.board.tide(-1)
	swimmer.hp = 3
	activate(s, swimmer)
	return A.wait(s, swimmer.serial).ok and not swimmer.alive()

func test_dismiss() -> bool:
	var s := battle()
	var a := s.create(0,"earth_1",Vector2i.ZERO)
	var b := s.create(0,"earth_2",Vector2i(1,1))
	var enemy := s.create(1,"earth_1",Vector2i(5,0))
	var before := snapshot(s)
	for id: int in [-1,0,1,enemy.serial,99]:
		assert(not A.dismiss(s,0,id).ok)
	assert(not A.dismiss(s,1,enemy.serial).ok and snapshot(s) == before)
	activate(s,a)
	assert(not A.dismiss(s,a.serial,b.serial).ok)
	activate(s,s.units[0])
	for u: Unit in [a,b]:
		assert(A.dismiss(s,0,u.serial).ok and not u.alive() and s.at(u.pos) == null)
		assert(not A.dismiss(s,0,u.serial).ok and T.ready(s) == s.units[0])
	return s.clock == before[0] and s.mp == before[6] and s.created == before[5] and T.economy(s,0).upkeep == 0

func test_tide_expiry_strands_new_unit() -> bool:
	var s := battle()
	s.board.tide(1)
	var swimmer := s.create(0,"water_3",Vector2i(2,2))
	T.advance(s,120,[])
	assert(s.board.offset == 0 and swimmer.hp == 10)
	activate(s,swimmer)
	assert(A.wait(s,swimmer.serial).ok and swimmer.hp == 7)
	s.board.tide(1)
	activate(s,swimmer)
	return A.wait(s,swimmer.serial).ok and swimmer.hp == 7
