extends "fixture.gd"

const Campaign = preload("../game/campaign.gd")
const Save = preload("../core/battle_save.gd")
const CPU = preload("../core/ai/cpu.gd")
const Battle = preload("../game/battle/battle.gd")

func test_round_trip() -> bool:
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i(1,1))
	u.hp = 8
	u.sat = 5
	u.remaining = 13
	u.flags |= 2
	s.board.tide(1)
	s.rng = 4294967295
	s.board.day_cycle_hours = 4
	s.units[1].wait = 4
	var copy := Save.decode(JSON.parse_string(JSON.stringify(Save.encode(s))))
	assert(snapshot(s)==snapshot(copy) and copy.board.day_cycle_hours==4)
	for i: int in 12:
		var events: Array = []
		var replay: Array = []
		var actor := T.advance_to_turn(s,events)
		var other := T.advance_to_turn(copy,replay)
		assert(actor.serial==other.serial and events==replay)
		var cmd := CPU.choose(s,actor.serial)
		var repeated := CPU.choose(copy,other.serial)
		assert(cmd==repeated)
		var result := A.apply(s,cmd)
		assert(result.ok and result==A.apply(copy,repeated))
		assert(snapshot(s)==snapshot(copy))
		if s.winner!=State.ONGOING:
			break
	return true

func test_progression() -> bool:
	var campaign := Campaign.new()
	campaign.start("female","Iris","class_17")
	var hero := campaign.hero()
	assert(hero.class_id=="class_17" and hero.art_id==Battle.Style.hero_id("female","class_17"))
	assert(campaign.substitute("{hero} · {hero}")=="Iris · Iris")
	assert(campaign.lines(0,"pre","zh").size()>0)
	assert(not campaign.select(-1) and not campaign.select(1))
	assert(campaign.complete(1).is_empty() and campaign.progress.cleared==0)
	assert(campaign.player({"player_master":"master_01"})==Campaign.masters.master_01)
	for i: int in Campaign.stages.size():
		var stage: Dictionary = Campaign.stages[i]
		var ui := Battle.new()
		ui.campaign = campaign
		ui.size = Vector2(1280,720)
		ui._ready()
		assert_opening_round_trip(ui.state)
		var expected: Array = campaign.player(stage).creatures
		if stage.get("player_master","hero")!="hero":
			expected = stage.get("player_creatures",expected)
		assert(ui.state.units[0].species==expected)
		assert(ui.state.units[1].species==stage.get("opponent_creatures",Campaign.masters[stage.opponent_id].creatures))
		assert(ui.state.units[1].id==Campaign.masters[stage.opponent_id].class_id and ui.cpu[1])
		ui.free()
		campaign.complete(i)
		assert(campaign.progress.cleared==i+1 and campaign.complete(i).is_empty())
		for id: String in stage.unlock_creatures:
			assert(id in campaign.progress.unlocked)
	assert(campaign.select(0) and campaign.complete(0).is_empty())
	assert(campaign.progress.cleared==Campaign.stages.size())
	assert(Campaign.masters.master_00.creatures.size()==4)
	if Campaign.Style.Pack.id!="demo":
		return campaign.hero().creatures.size()==24
	return campaign.hero().creatures==campaign.progress.unlocked

func stage_rosters(stage: Dictionary) -> Array:
	var original: Dictionary = Campaign.stages[0]
	Campaign.stages[0] = stage
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = Campaign.new()
	ui.campaign.start("female","Iris","class_00")
	ui._ready()
	Campaign.stages[0] = original
	assert_opening_round_trip(ui.state)
	for side: int in 2:
		var unit := ui.state.units[side]
		var index: int = stage.get(["player_adjustment","opponent_adjustment"][side],B.tuning.adjustment)
		assert(unit.adjustment==index and ui.state.mp[side]==B.classes[unit.id].adjustments[index].max_mp)
	var rosters := [ui.state.units[0].species,ui.state.units[1].species]
	ui.free()
	return rosters

func test_stage_rosters() -> bool:
	var stage := {"id":"ford","player_master":"master_01","opponent_id":"master_02"}
	var defaults := [Campaign.masters.master_01.creatures.duplicate(),Campaign.masters.master_02.creatures.duplicate()]
	stage_rosters(stage)
	stage.player_adjustment = 14.0
	stage.opponent_adjustment = 39
	stage.player_creatures = ["water_6"]
	stage.opponent_creatures = ["sky_6","earth_1"]
	assert(stage_rosters(stage)==[stage.player_creatures,stage.opponent_creatures])
	stage.erase("player_creatures")
	stage.erase("opponent_creatures")
	assert(stage_rosters(stage)==defaults)
	stage.player_master = "hero"
	stage.player_creatures = ["water_6"]
	stage.opponent_creatures = []
	return stage_rosters(stage)==[Campaign.masters.master_00.creatures,[]]

func test_invalid_stage_roster() -> bool:
	var stage := {"id":"ford","opponent_creatures":["earth_1","fire_7"]}
	var message := Battle.roster_error(stage)
	assert(message.contains("ford.opponent_creatures") and message.contains("fire_7"))
	stage.opponent_creatures = []
	stage.player_creatures = ["sky_0"]
	assert(Battle.roster_error(stage).contains("sky_0"))
	stage.player_creatures = "earth_1"
	return Battle.roster_error(stage).contains("player_creatures")

func test_invalid_adjustment() -> bool:
	for bad: Variant in [-1,40,0.5,"3",null]:
		assert(Battle.roster_error({"id":"ford","player_adjustment":bad}).contains("player_adjustment"))
		assert(Battle.roster_error({"id":"ford","opponent_adjustment":bad}).contains("opponent_adjustment"))
		assert(not State.new().setup(battle().board,1,[{"id":"class_00","adjustment":bad},{"id":"class_01"}]))
	return true

func test_demo_summon_costs() -> bool:
	var state := battle()
	var config: Dictionary = Battle.Style.Pack.json_at("res://themes/demo/pack.json")
	assert(state.setup_skirmish(state.board,1,"class_04","class_24",int(config.skirmish_adjustment)))
	var master := state.units[0]
	for id: String in master.species:
		assert(A.can_summon(state,master,id,Vector2i.ONE) or A.can_summon(state,master,id,Vector2i(1,2)),id)
	return true

func test_skirmish_rosters() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_master(0,1)
	for side: int in 2:
		var master := ui.state.units[side]
		assert(master.species.size()==24 and master.species==B.creatures.keys())
		assert(master.adjustment==Battle.Style.Pack.skirmish_adjustment)
		for id: String in master.species:
			assert(ui.state.mp[side]>=B.creatures[id].summon_mp)
		master.species = ["earth_1"]
	ui.resume_data = Save.encode(ui.state)
	assert(ui.setup())
	for side: int in 2:
		assert(ui.state.units[side].species==B.creatures.keys())
	ui.free()
	return true

func test_placements() -> bool:
	var s := battle()
	var board := s.board
	board.placements = [{"side":0,"creature":"earth_1","x":3,"y":1},
		{"side":1,"creature":"earth_1","x":5,"y":0}]
	var players := [{"id":"class_00","species":[]},{"id":"class_01"}]
	var allies := [{"from":"master_01","creature":"earth_1","count":2},
		{"from":"master_02","creature":"fire_1","count":1}]
	assert(s.setup(board,1,players,allies))
	assert(s.created==[4,2] and s.board.owners[Vector2i(3,1)]==0)
	assert(s.units[2].pos==Vector2i(3,1) and s.units[3].side==1)
	for u: Unit in s.units.slice(4):
		assert(u.side==0 and H.distance(u.pos,s.units[0].pos)==1 and s.at(u.pos)==u)
		assert(M.cost(s.board.tile(u.pos),B.creatures[u.id],true)>=0)
	assert(T.economy(s,0).upkeep==s.units[2].upkeep()*2+s.units[5].upkeep())
	board.placements = []
	assert(s.setup(board,1,players,allies) and s.created==[4,1])
	board.placements = [{"side":0,"creature":"fire_1","x":1,"y":2}]
	return not s.setup(board,1,players)

func test_save_envelope() -> bool:
	const Saves = preload("../game/saves.gd")
	var story := Campaign.new()
	story.start("male","山 · A","class_12")
	story.complete(0)
	var data := {"progress":story.progress,"stage":story.selected}
	var restored := Saves.unpack("slot1",Saves.pack(data))
	assert(restored==data and restored.progress.cleared is int)
	assert(Saves.unpack("settings",Saves.pack(Saves.OPTIONS))==Saves.OPTIONS)
	assert(Saves.unpack("slot2","{").is_empty())
	assert(Saves.unpack("slot3",Saves.pack({"progress":{}})).is_empty())
	return Saves.unpack("auto",'{"version":2,"payload":{"progress":{}}}').is_empty()

func test_stage_map_and_fallback() -> bool:
	var story := Campaign.new()
	var stage: Dictionary = Campaign.stages[0]
	var board := story.board_for(stage,Battle.MAPS[0])
	var map_data: Dictionary = Battle.Style.Pack.json_at(Battle.Style.Pack.resolve("maps/%s.json"%stage.id))
	assert(board.size==Vector2i(map_data.width,map_data.height) and board.day_cycle_hours==map_data.day_cycle_hours)
	var missing := {"id":"missing_stage","map_features":{"lighting":"indoor_dark","start_time":"05:45"}}
	board = story.board_for(missing,Battle.MAPS[0])
	assert(board.lighting=="indoor_dark" and board.start_time==345)
	story.start("female","Rin","class_00")
	var lines := story.lines(0,"defeat","en")
	return not lines.is_empty() and not lines[0].text.contains("{hero}")

func test_invalid_snapshot() -> bool:
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i(1,1))
	var saved := Save.encode(s)
	for change: Dictionary in [{"terrain":[]},{"terrain":[[]]},{"terrain":[[999]]},{"heights":[[0]]},
			{"starts":[[0,0],[0,0]]},{"starts":[[0,0],[1,-1]]},{"owners":[[3,1,2]]},
			{"day_cycle_hours":0},{"placements":[{}]},{"lighting":false}]:
		var bad := saved.duplicate(true)
		bad.board.merge(change,true)
		assert(Save.decode(bad)==null)
	for change: Dictionary in [{"id":"missing"},{"serial":2},{"pos":[6,1]},{"pos":[5,1]},
			{"pos":[0.5,1]},{"side":1},{"facing":6},{"flags":3},{"adjustment":40},
			{"skills":["spell_burst","spell_burst","spell_burst","spell_burst","spell_burst","spell_burst","spell_burst"]},{"species":["sky_1","sky_1"]},
			{"species":["missing"]},{"skills":["missing"]},{"skills":["skill_sky_2"]},{"hp":false}]:
		var bad := saved.duplicate(true)
		bad.units[0].merge(change,true)
		assert(Save.decode(bad)==null)
	for change: Dictionary in [{"units":[null,null]},{"created":[1,1]},{"mp":[0]},{"mp":[-1,0]},
			{"rng":-1},{"clock":false},{"fixed_period":3},{"winner":1},{"multiplier":[]}]:
		var bad := saved.duplicate(true)
		bad.merge(change,true)
		assert(Save.decode(bad)==null)
	saved.units[2].erase("wait")
	assert(Save.decode(saved)==null)
	saved = Save.encode(s)
	saved.units[2].level = 0
	assert(Save.decode(saved)==null)
	# A dead unit keeps its serial and may share its old cell with a living unit.
	u.change_hp(-10,[])
	s.create(1,"water_2",u.pos)
	return snapshot(s)==snapshot(Save.decode(Save.encode(s)))

func test_saved_battles() -> bool:
	const Saves = preload("../game/saves.gd")
	var story := Campaign.new()
	story.start("female","Rin","class_00")
	var data := {"progress":{},"battle":Save.encode(battle()),"cpu":[false,true],"selected":[0,1],"map_index":0}
	var errors := {}
	assert(Saves.unpack("slot1",Saves.pack(data),errors)==data and errors.is_empty())
	data.progress = story.progress
	data.stage = 0
	assert(Saves.unpack("slot1",Saves.pack(data))==data)
	for change: Dictionary in [{"cpu":[1,0]},{"selected":[-1,0]},{"selected":[0,1.5]},
			{"map_index":Campaign.maps.size()},{"stage":1},{"stage":false},{"battle":[]},{"battle":{}}]:
		var bad := data.duplicate(true)
		bad.merge(change,true)
		assert(Saves.unpack("slot1",Saves.pack(bad)).is_empty())
	for change: Dictionary in [{"class_id":"missing"},{"name":false},{"gender":1},{"unlocked":["missing"]},{"cleared":-1}]:
		var bad := data.duplicate(true)
		bad.progress.merge(change,true)
		assert(Saves.unpack("slot1",Saves.pack(bad)).is_empty())
	for prefs: Dictionary in [{"lang":"missing"},{"speed":0},{"music":101},{"mute":0}]:
		assert(Saves.unpack("settings",Saves.pack(prefs)).is_empty())
	assert(Saves.unpack("settings",Saves.pack({"lang":"en"}))=={"lang":"en"})
	assert(Saves.unpack("slot1",'{"version":2}',errors).is_empty() and errors.slot1=="unsupported_save")
	assert(Saves.unpack("slot1",'{"version":false}',errors).is_empty() and errors.slot1=="invalid_save")
	return Saves.unpack("slot1",Saves.pack(data),errors)==data and errors.is_empty()

func test_corrupt_slot_keeps_progress() -> bool:
	const Main = preload("../game/main.gd")
	var game := Main.new()
	game.add_child(game.menu)
	game.story = Campaign.new()
	game.story.start("female","Rin","class_00")
	game.battle = Battle.new()
	game.battle.size = Vector2(1280,720)
	game.battle._ready()
	var data := game.payload()
	data.battle.board.terrain = []
	game.slots.test_corrupt = game.Saves.unpack("test_corrupt",game.Saves.pack(data),game.slot_errors)
	var before := game.battle.state
	game.page = "continue"
	game.slot("test_corrupt")
	assert(game.page=="continue" and game.notice=="invalid_save" and game.battle.state==before and game.story.progress.name=="Rin")
	game.page = "save"
	game.slot("test_corrupt")
	assert(game.overwrite=="test_corrupt")
	game.battle.free()
	game.free()
	return true

func assert_opening_round_trip(s: State) -> void:
	var saved := Save.encode(s)
	var restored := Save.decode(JSON.parse_string(JSON.stringify(saved)))
	assert(restored and Save.encode(restored)==saved)

func test_opening_rosters_round_trip() -> bool:
	var s := battle()
	var duplicate := ["earth_1","earth_1","fire_1"]
	for key: String in ["player_creatures","opponent_creatures"]:
		var stage := {"id":"ford"}
		stage[key] = duplicate
		var error := Battle.roster_error(stage)
		assert(error.contains(key) and error.contains("duplicate") and error.contains("earth_1"))
	for bad: Dictionary in [{"species":duplicate},{"species":["unknown"]},{"skills":["skill_sky_2"]},
			{"skills":["spell_burst","spell_burst"]}]:
		var player := {"id":"class_01"}
		player.merge(bad)
		assert(not s.setup(s.board,1,[{"id":"class_00"},player]))
	for roster: Array in [[],["fire_1","earth_1"],B.creatures.keys()]:
		assert(s.setup(s.board,1,[{"id":"class_00","skills":[]},{"id":"class_01","species":roster}]))
		assert_opening_round_trip(s)
	return true

func test_crystal_ownership_round_trip() -> bool:
	var s := battle()
	var saved := Save.encode(s)
	assert(saved.board.owners.size()==2)
	for owners: Array in [[],[[0,1,0]],[[0,1,0],[0,1,0]],[[0,1,0],[1,1,-1]],[[0,1,0],[3,1,1],[1,1,-1]]]:
		saved.board.owners = owners
		assert(not Save.valid_board(saved.board) and Save.decode(saved)==null)
	saved.board.owners = [[0,1,0],[3,1,-1]]
	var restored := Save.decode(saved)
	assert(restored and restored.board.owners[Vector2i(3,1)]==-1)
	restored.board.owners.erase(Vector2i(3,1))
	return not s.setup_skirmish(restored.board,1,"class_00","class_01")

func test_invalid_write_keeps_save() -> bool:
	const Saves = preload("../game/saves.gd")
	var handle := FileAccess.create_temp(FileAccess.WRITE,"hex-save","json")
	var path := handle.get_path_absolute()
	handle.close()
	var data := {"progress":{},"battle":Save.encode(battle()),"cpu":[false,true],"selected":[0,1],"map_index":0}
	assert(Saves.write_file(path,"slot1",data))
	var original := FileAccess.get_file_as_string(path)
	assert(Saves.unpack("slot1",original)==data)
	var duplicate := data.duplicate(true)
	duplicate.battle.units[1].species = ["earth_1","earth_1"]
	data.battle.board.owners = []
	for bad: Dictionary in [duplicate,data]:
		assert(not Saves.write_file(path,"slot1",bad))
		assert(FileAccess.get_file_as_string(path)==original and not FileAccess.file_exists(path+".tmp"))
	return true

func test_stage_ids() -> bool:
	const Saves = preload("../game/saves.gd")
	var original := Campaign.stages
	Campaign.stages = [{"id":"first","unlock_creatures":[]},{"id":"last","unlock_creatures":[]}]
	var story := Campaign.new()
	story.start("female","Rin","class_00")
	story.complete(0)
	var data := {"progress":story.progress,"stage":story.selected}
	var legacy := data.duplicate(true)
	legacy.progress.erase("cleared_ids")
	legacy.progress.erase("next_id")
	assert(Saves.unpack("auto",JSON.stringify({"version":1,"payload":legacy}))==data)
	var encoded := Saves.pack(data)
	assert(JSON.parse_string(encoded).payload.stage_id=="last")
	Campaign.stages.reverse()
	Campaign.stages.insert(0,{"id":"new","unlock_creatures":[]})
	var loaded := Saves.unpack("auto",encoded)
	story.progress = loaded.progress
	assert(loaded.stage==1 and story.select(2) and not story.select(0))
	story.complete(1)
	assert(story.selected==0 and story.progress.cleared_ids==["first","last"])
	story.complete(0)
	var complete := Saves.pack({"progress":story.progress,"stage":story.selected})
	Campaign.stages.append({"id":"extra"})
	assert(Saves.unpack("auto",complete).progress.next_id=="extra")
	Campaign.stages.remove_at(2)
	assert(Saves.unpack("auto",encoded).is_empty())
	Campaign.stages = original
	return true

class StoryGame extends "res://game/main.gd":
	var saved: String

	func configure_window() -> void:
		pass

	func autosave() -> void:
		saved = Saves.pack(payload())

func test_rewards_and_endings() -> bool:
	var original := Campaign.stages
	Campaign.stages = Battle.Style.Pack.json_at("res://tests/extended/campaign.json")
	Campaign.stages[0].erase("opponent_creatures")
	Campaign.stages[0].collectibles[0].creature = "earth_1"
	assert(Campaign.validation_error()=="")
	var game := StoryGame.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(game)
	game.prefs.lang = "en"
	game.new_game()
	game.start()
	assert(game.story.collection().is_empty())
	game.phase = "post"
	game.next_phase()
	assert(game.acquired.size()==1 and game.story.collection()[0].stage.en=="Reedwater Ford")
	game.show_page("album")
	assert(game.menu.album_index==0 and Battle.Style.art(game.acquired[0].image)!=null)
	game.back()
	game.choose_ending(Campaign.endings()[0])
	assert(game.phase=="ending" and game.menu.speaker(game.lines[0])=="Ferryman")
	assert(game.story.progress.name in game.lines[0].text)
	game.advance(true)
	game.slots.test = game.Saves.unpack("auto",game.saved)
	game.slot("test")
	assert(game.story.progress.ending=="stay" and game.story.collection().size()==1)
	game.choose_ending(Campaign.endings()[1])
	assert(game.page=="stages" and game.story.progress.ending=="stay")
	game.select_stage(0)
	game.phase = "post"
	game.next_phase()
	assert(game.acquired.is_empty() and game.story.collection().size()==1)
	game.free()
	Campaign.stages = original
	return true

func test_campaign_validation() -> bool:
	var original := Campaign.stages
	var stage: Dictionary = original[0]
	Campaign.stages = [stage,stage]
	assert("id" in Campaign.validation_error())
	for change: Dictionary in [{"name":{}},{"opponent_id":"unknown"},{"player_master":null},{"player_adjustment":1.5},
			{"reinforcements":[{"creature":"missing","count":1}]},{"reinforcements":[{"creature":"earth_1","count":0}]},
			{"map_features":{"lighting":42}},{"opponent_adjustment":40},{"unlock_creatures":["unknown"]},{"collectibles":[{}]},{"endings":[{}]}]:
		Campaign.stages = [stage.merged(change,true)]
		assert(change.keys()[0] in Campaign.validation_error())
	Campaign.stages = original
	return Campaign.validation_error().is_empty()
