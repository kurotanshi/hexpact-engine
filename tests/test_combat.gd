extends "fixture.gd"

func test_damage_curve() -> bool:
	var expected: Array = [0,0,0,0,0,5,12,22,40,60,80,100,120,140,160,190,230,290,380,490,
		610,740,870,1000,1130,1260,1390,1520,1650,1780,1910,2030,2150,2260,2370,2470,
		2570,2670,2770,2870,2970,3070,3170,3270,3370,3470,3570,3670,3770,3870,3970,
		4070,4170,4270,4370,4470,4570,4670,4770,4870]
	assert(B.damage == expected and B.curve(-1) == 0 and B.curve(60) == 4870)
	var s: State = battle()
	var u: Unit = s.create(0, "earth_1", Vector2i.ONE)
	var v: Unit = s.create(1, "water_1", Vector2i(2, 1))
	# 8 - 5 + 4 + 16 + facing.
	for i: int in 6:
		v.facing = i
		assert(C.damage(s, u, v, u.basic()) == [6,6,7,8,7,6][i])
	v.facing = 3
	v.pos = Vector2i(3, 1)
	assert(C.damage(s, u, v, u.basic()) == 6)
	v.pos = Vector2i(2, 1)
	s.multiplier = 15
	assert(C.damage(s, u, v, u.basic()) == 12)
	s.multiplier = null
	var effect: Dictionary = u.basic().duplicate()
	effect.correction = 100
	assert(C.damage(s, u, v, effect) == 10)
	effect.correction = -100
	assert(C.damage(s, u, v, effect) == 0)
	return C.damage(s, s.units[0], v, B.actions[12]) == 2

func test_ranged_height() -> bool:
	var s: State = battle()
	s.board.heights = s.board.heights.duplicate(true)
	var u: Unit = s.create(0, "earth_3", Vector2i(1, 3))
	var v: Unit = s.create(1, "fire_1", Vector2i(2, 3))
	# Adjacent target, ranged action. Front index = 12 - 8 + 4 + 10 + 4 = 22.
	# The next facing adds one, distinguishing indices that round to the same HP.
	var indices: Array[int] = [20, 20, 21, 22, 23, 24, 24]
	for dh: int in range(-3, 4):
		s.board.heights[3][1] = maxi(dh, 0)
		s.board.heights[3][2] = maxi(-dh, 0)
		for facing: int in [0, 1]:
			v.facing = facing
			var expected: int = (B.curve(indices[dh + 3] + facing) + 127) >> 8
			assert(C.damage(s, u, v, u.basic()) == expected)
	var per_level: int = B.tuning.height_per_level
	B.tuning.height_per_level = 0
	var disabled: int = C.damage(s, u, v, u.basic())
	B.tuning.height_per_level = per_level
	return disabled == 4 # Index 23 instead of 25 at +3.

func test_height_magic_and_exclusions() -> bool:
	var s: State = battle()
	s.board.heights = s.board.heights.duplicate(true)
	var caster: Unit = s.create(0, "fire_5", Vector2i(1, 3))
	var defender: Unit = s.create(1, "earth_4", Vector2i(2, 3))
	defender.facing = 0
	assert(C.damage(s, caster, defender, B.actions[21]) == 2)
	s.board.heights[3][1] = 1
	assert(C.damage(s, caster, defender, B.actions[21]) == 3)
	var melee: Unit = s.create(0, "earth_1", Vector2i(4, 3))
	var enemy: Unit = s.create(1, "water_1", Vector2i(5, 3))
	enemy.facing = 0
	var area: Unit = s.create(1, "sky_2", Vector2i(4, 1))
	assert(C.damage(s, melee, enemy, melee.basic()) == 6)
	assert(C.damage(s, area, melee, B.actions[20]) == 5)
	s.board.heights[3][5] = 1
	s.board.heights[1][4] = 2
	assert(C.damage(s, melee, enemy, melee.basic()) == 6)
	return C.damage(s, area, melee, B.actions[20]) == 5

func test_ranged_height_includes_tide() -> bool:
	var s: State = battle()
	var u: Unit = s.create(0, "water_3", Vector2i(3, 2))
	var v: Unit = s.create(1, "fire_1", Vector2i(5, 3))
	v.facing = H.direction(v.pos, u.pos)
	assert(C.damage(s, u, v, u.basic()) == 8)
	s.board.tide(1)
	return C.damage(s, u, v, u.basic()) == 9

func test_hp_restoration_examples() -> bool:
	var s: State = battle()
	s.fixed_period = 0
	for action: int in [22,23,24]:
		var u: Unit = s.create(0, ["sky_5","earth_5","water_5"][action - 22], Vector2i.ZERO)
		for level: int in [1,2,3]:
			u.level = level
			var expected: int = [[-6,-6,-6],[-2,-3,-4],[-3,-4,-5]][action - 22][level - 1]
			assert(C.damage(s, u, s.units[0], B.actions[action]) == expected)
		u.change_hp(-1, [])
		activate(s, u)
		assert(A.cast(s, u.serial, u.skills[0], u.pos).ok)
		assert(u.hp == 10 and u.sat == 2)
		u.change_hp(-10, [])
	return true

func test_range_and_obstacles() -> bool:
	var s: State = battle()
	s.board.heights = s.board.heights.duplicate(true)
	var a: Vector2i = Vector2i(0, 3)
	var b: Vector2i = Vector2i(2, 3)
	var line: Dictionary = B.actions[33].duplicate()
	line.range = 2
	assert(C.reaches(s, a, b, line))
	var blocker: Unit = s.create(0, "earth_1", Vector2i(1, 3))
	assert(not C.reaches(s, a, b, line))
	assert(C.reaches(s, a, b, B.basics[2]))
	assert(C.reaches(s, a, b, B.actions[30], true))
	assert(C.reaches(s, a, b, B.actions[12]))
	blocker.change_hp(-10, [])
	s.board.heights[3][1] = 2
	assert(C.reaches(s, a, b, line) and not C.reaches(s, a, b, B.actions[30], true))
	s.board.heights[3][1] = 6
	assert(C.reaches(s, a, b, B.basics[2]) and not C.reaches(s, a, b, line))
	s.board.heights[3][1] = 7
	assert(not C.reaches(s, a, b, B.basics[2]))
	s.board.heights[3][1] = 0
	s.board.heights[3][2] = 2
	var arc: Dictionary = B.basics[2].duplicate()
	arc.range = 1
	assert(not C.reaches(s, a, b, line) and not C.reaches(s, b, a, line))
	assert(not C.reaches(s, a, b, arc) and C.reaches(s, b, a, arc))
	s.board.heights[3][2] = 1
	assert(not C.reaches(s, b, a, arc))
	a = Vector2i(1, 0)
	b = Vector2i(3, 0)
	assert(not C.reaches(s, a, b, line) and not C.reaches(s, a, b, B.basics[2]))
	assert(C.reaches(s, a, b, B.actions[12]))
	s.board.heights[0][3] = 100
	return C.reaches(s, Vector2i(2, 0), Vector2i(4, 0), line)

func test_durations_and_sat_examples() -> bool:
	var s: State = battle()
	var ice: Unit = s.create(0, "water_4", Vector2i.ONE)
	var stone: Unit = s.create(1, "earth_6", Vector2i(2, 1))
	var clean: Unit = s.create(0, "sky_1", Vector2i(1, 0))
	for period: int in 3:
		s.fixed_period = period
		assert(S.duration(s, stone, B.actions[25]) == [200,160,240][period])
		assert(S.duration(s, ice, B.actions[26]) == [100,120,80][period])
	s.fixed_period = 0
	activate(s, ice)
	assert(A.cast(s, ice.serial, "skill_water_4", stone.pos).ok)
	assert(ice.sat == 38 and stone.remaining == 100 and stone.flags & 4)
	assert(S.status(s, ice, stone, B.actions[26], []) == 0)
	stone.remaining = 101
	stone.flags = 0x4001
	assert(S.status(s, ice, stone, B.actions[26], []) == 0 and stone.flags == 0x4001)
	assert(stone.remaining == 101)
	stone.remaining = 0
	stone.clear_status()
	activate(s, stone)
	assert(A.cast(s, stone.serial, "skill_earth_6", ice.pos).ok)
	assert(ice.remaining == 200 and ice.flags == 0x4002)
	T.advance(s, 100, [])
	activate(s, clean)
	assert(A.cast(s, clean.serial, "skill_sky_1", ice.pos).ok)
	return clean.sat == 38 and ice.remaining == 0 and ice.flags == 0x4000 and ice.wait == 100

func test_sat_level_weights() -> bool:
	var s := battle()
	var low := s.create(0,"earth_1",Vector2i.ONE)
	var high := s.create(1,"earth_1",Vector2i(2,1))
	high.level = 2
	assert(G.hp_score(low,high,-10)==30)
	return G.hp_score(high,low,-10)==8

func test_sat_accumulation() -> bool:
	var s: State = battle()
	var u: Unit = s.create(0, "earth_1", Vector2i.ONE)
	var enemy: Unit = s.create(1, "earth_1", Vector2i(2, 1))
	assert(G.hp_score(u, enemy, -10) == 15 and G.hp_score(u, u, -3) == 0)
	assert(G.hp_score(u, enemy, 2) == 0 and G.hp_score(u, s.units[1], -1) == 6)
	assert(G.score(s.units[0], enemy, 100) == 0)
	u.hp = 4
	G.award(u, 99, [])
	assert(u.level == 1 and u.sat == 99)
	G.award(u, 102, [])
	assert(u.level == 3 and u.sat == 1 and G.weight(u) == 64 and u.stat("attack") == 14)
	G.award(u, 200, [])
	return u.level == 3 and u.sat == 100 and u.hp == 4

func test_global_and_single_spells() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	var ally: Unit = s.create(0, "earth_1", Vector2i.ONE)
	var enemy: Unit = s.create(1, "earth_1", Vector2i(2, 1))
	var dead: Unit = s.create(0, "fire_1", Vector2i.ZERO)
	dead.change_hp(-10, [])
	u.pos = Vector2i(0, 2)
	u.hp = 3
	ally.hp = 7
	enemy.hp = 6
	assert(A.cast(s, 0, "spell_renew").ok)
	assert(u.hp == 3 and ally.hp == 8 and enemy.hp == 6 and dead.hp == 0)
	activate(s, u)
	assert(A.cast(s, 0, "spell_bind", enemy.pos).ok)
	assert(enemy.flags == 0x4001 and enemy.remaining == 100 and u.sat == 0)
	activate(s, s.units[1])
	assert(A.cast(s, 1, "spell_cleanse", enemy.pos).ok)
	assert(enemy.remaining == 0 and enemy.hp == 6 and enemy.wait == 100)
	activate(s, s.units[1])
	return A.cast(s, 1, "spell_burst", ally.pos, Vector2i(3, 1)).ok and ally.hp < 8

func test_areas() -> bool:
	for id: String in ["sky_2","earth_4"]:
		var s: State = battle()
		var u: Unit = s.create(0, id, Vector2i(2, 1))
		var ally: Unit = s.create(0, "earth_1", Vector2i.ONE)
		s.units[1].pos = Vector2i(1, 2)
		activate(s, u)
		assert(A.cast(s, u.serial, u.skills[0], Vector2i(2, 2)).ok)
		assert(ally.hp < 10 and u.hp < 10 and s.units[1].hp < 10)
		activate(s, u)
		assert(A.cast(s, u.serial, u.skills[0], ally.pos).ok and ally.hp < 9)
	for id: String in ["fire_4","water_6","sky_6"]:
		var s: State = battle()
		var side: int = 1 if id == "water_6" else 0
		var u: Unit = s.create(side, id, Vector2i.ONE)
		s.units[0].hp = 1
		s.units[1].pos = Vector2i(2, 1)
		s.units[1].hp = 1
		activate(s, u)
		assert(not A.cast(s, u.serial, u.skills[0], s.units[1].pos).ok)
		assert(A.cast(s, u.serial, u.skills[0]).ok)
		assert(not s.units[0].alive() and not s.units[1].alive())
		assert(s.winner == 1 - side and u.hp == 10 and T.next(s) == null)
	return true

func test_element_affinities() -> bool:
	var expected := {16:"strong",1:"weak",6:"resisted",10:"neutral"}
	for attacker: int in range(5):
		for defender: int in range(5):
			var index: int = 10 if attacker==0 or defender==0 else B.elements[attacker-1][defender-1]
			assert(C.affinity_index(attacker,defender)==index)
			assert(C.affinity(attacker,defender)==expected[index])
			if index==16:
				assert(C.beats(attacker)==defender)
				assert(C.beats(defender,true)==attacker)
	return C.beats(0)==0 and C.beats(0,true)==0
