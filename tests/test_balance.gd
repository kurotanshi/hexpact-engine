extends "fixture.gd"

const Score = preload("../core/ai/scoring.gd")

func test_balance_ids() -> bool:
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/balance_ids.json"))
	for id: Variant in cases.valid:
		assert(B.valid_content_id(id),str(id))
	for id: Variant in cases.invalid:
		assert(not B.valid_content_id(id),str(id))
	return true

func test_bad_balance_files() -> bool:
	var handle := FileAccess.create_temp(FileAccess.WRITE,"hex-balance","tmp")
	var folder := handle.get_path_absolute()+".d"
	handle.close()
	assert(DirAccess.make_dir_absolute(folder)==OK)
	var before := [B.creatures,B.spells,B.basics,B.actions,B.masters]
	var cases := {
		"masters":[[{"id":"new"}],[{"id":"master_00","class_id":"bad"}],
			[{"id":"master_00","creatures":["bad"]}],[{"id":"master_00","creatures":["earth_1","earth_1"]}],
			[{"id":"master_00","name":"bad"}],[{"id":"master_00"},{"id":"master_00"}]],
		"creatures":["{","{}",[null],[{}],[{"id":"class_01"}],[{"id":"earth_1"},{"id":"earth_1"}],
			[{"id":"earth_1","basic":999}],[{"id":"earth_1","skill":"missing"}],
			[{"id":"earth_1","skill":"spell_bind"}],[{"id":"earth_1","upkeep":0}]],
		"spells":[[{"id":"skill_water_2","action":20}],[{"id":"skill_water_2","action":16}],
			[{"id":"skill_fire_4","radius":3}],[{"id":"skill_sky_2","radius":2}],
			[{"id":"skill_water_4","mask":3}],[{"id":"skill_water_4","correction":31}],
			[{"id":"spell_bind","correction":11}],[{"id":"skill_sky_1","mp":-1}]],
		"basics":[[{"id":"1"}],[{"id":1,"mp":1}],[{"id":2,"arc":17}],[{"id":1,"mode":8}]],
	}
	for name: String in cases:
		var path := folder.path_join(name+".json")
		for data: Variant in cases[name]:
			var file := FileAccess.open(path,FileAccess.WRITE)
			assert(file.store_string(data if data is String else JSON.stringify(data)))
			file.close()
			var problem := B.load_balance(folder)
			assert(problem.contains(folder),str(data))
			assert(before==[B.creatures,B.spells,B.basics,B.actions,B.masters])
		assert(DirAccess.remove_absolute(path)==OK)
	return DirAccess.remove_absolute(folder)==OK

func test_effect_diagnostics() -> bool:
	var spell: Dictionary = B.spells.spell_bind
	for field: String in ["kind","mode","variant","handler"]:
		assert(B.effect_error(spell.merged({field:9},true),false).contains(field+"=9"))
	assert(B.effect_error(spell.merged({"mode":5},true),false).contains("mode=5"))
	return B.effect_error(spell.merged({"radius":1},true),false).contains("radius 0")

func test_creature_limits() -> bool:
	var row: Dictionary = B.creatures.earth_1.duplicate(true)
	var tables := {"spells":B.spells,"basics":B.basics}
	for bad: Dictionary in [{"cycle":3},{"element":"unknown"},{"movement":5},{"timing":399},{"timing":1601},
			{"summon_mp":0,"upkeep":0},{"move":2.5},{"levels":[]},{"levels":[{},null,null]}]:
		assert(not B.creature_error(row.merged(bad,true),tables).is_empty())
	row.levels[1].speed = 0
	return not B.creature_error(row,tables).is_empty()

func test_area_cache_per_skill() -> bool:
	var s := battle()
	var enemy := s.create(1,"earth_1",Vector2i(2,1))
	var scoring := Score.new(s,0)
	var effect: Dictionary = B.spells.skill_sky_2
	var stronger := effect.merged({"id":"skill_custom","correction":50},true)
	var first := scoring.area_value(effect,enemy.pos)
	var second := scoring.area_value(stronger,enemy.pos)
	return first!=second and second==scoring.hp_value(enemy,stronger)

func test_extended_move_budget() -> bool:
	var s := battle()
	var u := s.create(0,"sky_1",Vector2i.ONE)
	var row: Dictionary = B.creatures[u.id]
	var original: int = row.move
	row.move = 100
	var expected := M.routes(s,u)
	row.move = 1000000
	var actual := M.routes(s,u)
	row.move = original
	return actual==expected and not actual.stops.is_empty()
