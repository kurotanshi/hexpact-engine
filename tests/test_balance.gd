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
		"masters":[[{"id":"master_00","skills":null}],[{"id":"master_00","skills":[{}]}],
			[{"id":"master_00","skills":["spell_bind","spell_bind"]}],
			[{"id":"master_00","skills":["skill_sky_2"]}],[{"id":"master_00","skills":["missing"]}],
			[{"id":"master_17","class_id":"class_03","creatures":[]}],
			[{"id":"master_17","class_id":"class_03","creatures":[],"skills":[],"skirmish":1}],
			[{"id":"master_017","class_id":"class_03","creatures":[],"skills":[]}],
			[{"id":"master_17\n","class_id":"class_03","creatures":[],"skills":[]}],
			[{"id":"new"}],[{"id":"master_00","class_id":"bad"}],
			[{"id":"master_00","creatures":["bad"]}],[{"id":"master_00","creatures":["earth_1","earth_1"]}],
			[{"id":"master_00","name":"bad"}],[{"id":"master_00"},{"id":"master_00"}]],
		"creatures":["{","{}",[null],[{}],[{"id":"class_01"}],[{"id":"earth_1"},{"id":"earth_1"}],
			[{"id":"earth_1","basic":999}],[{"id":"earth_1","skill":"missing"}],
			[{"id":"earth_1","skill":"spell_bind"}],[{"id":"earth_1","upkeep":0}]],
		"spells":[[{"id":"spell_bind","master":false}],[{"id":"skill_water_2","master":1}],
			[{"id":"skill_water_2","master":true}],[{"id":"skill_water_2","action":20}],[{"id":"skill_water_2","action":16}],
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

func test_master_loadouts() -> bool:
	var base := battle()
	assert(base.units[0].skills==B.default_master_skills() and base.units[0].skills.size()==6)
	for bad: Variant in [null,{},[],false,{"class_id":1},{"class_id":"class_00","skills":"spell_bind"}]:
		assert(not base.setup_skirmish(base.board,1,bad,"class_01"))
	var spell: Dictionary = B.spells.spell_bind.merged({"id":"spell_new","master":true,"action":48},true)
	assert(B.effect_error(spell,false).is_empty())
	for correction: int in [-50,11]:
		assert(B.effect_error(spell.merged({"correction":correction},true),false).contains("duration"))
	var original := B.spells
	B.spells = original.merged({"spell_new":spell})
	var ok := exercise_master_loadouts(base)
	B.spells = original
	return ok

func exercise_master_loadouts(state: State) -> bool:
	const Save = preload("../core/battle_save.gd")
	var first := {"class_id":"class_00","skills":["spell_new","spell_renew"],"creatures":[]}
	var second := {"class_id":"class_01","skills":[]}
	assert(state.setup_skirmish(state.board,1,first,second,14))
	first.skills.clear()
	assert(state.units[0].skills==["spell_new","spell_renew"] and state.units[1].skills.is_empty())
	assert(state.units[0].species==B.creatures.keys())
	var victim := state.create(1,"earth_1",Vector2i.ONE)
	assert(not A.cast(state,0,"spell_bind",victim.pos).ok)
	assert(A.cast(state,0,"spell_new",victim.pos).ok and victim.remaining>0)
	var saved := Save.encode(state)
	assert(snapshot(Save.decode(saved))==snapshot(state))
	var seven := B.default_master_skills()+["spell_new"]
	for bad: Variant in [seven,["skill_water_2"],["spell_new","spell_new"],[{}],null]:
		saved.units[0].skills = bad
		assert(not Save.decode(saved))
		first.skills = bad
		assert(not state.setup_skirmish(state.board,1,first,second))
	return true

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
