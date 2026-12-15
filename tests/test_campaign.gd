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
	var rosters := [ui.state.units[0].species,ui.state.units[1].species]
	ui.free()
	return rosters

func test_stage_rosters() -> bool:
	var stage := {"id":"ford","player_master":"master_01","opponent_id":"master_02"}
	var defaults := [Campaign.masters.master_01.creatures.duplicate(),Campaign.masters.master_02.creatures.duplicate()]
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

func test_skirmish_rosters() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_master(0,1)
	for side: int in 2:
		var master := ui.state.units[side]
		assert(master.species.size()==24 and master.species==B.creatures.keys())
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
