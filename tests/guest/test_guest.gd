extends "../fixture.gd"

const Battle = preload("res://game/battle/battle.gd")
const Saves = preload("res://game/saves.gd")
const Replay = preload("res://core/battle_replay.gd")

func test_campaign_only_master() -> bool:
	assert(Battle.Style.Pack.balance_error.is_empty())
	assert(Battle.Campaign.validation_error().is_empty())
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = Battle.Campaign.new()
	ui.campaign.start("male","Test","class_04")
	ui._ready()
	assert(ui.masters.size()==2 and ui.masters[1].id=="master_01")
	assert(ui.names[1].id=="master_17" and ui.names[1].name.en=="Mistwarden")
	var enemy := ui.state.units[1]
	assert(enemy.id=="class_03" and enemy.skills==["spell_bind"] and enemy.species==["earth_1","water_1"])
	var data := {"progress":ui.campaign.progress,"stage":0,"map_index":0,"cpu":ui.cpu,
		"selected":ui.selected,"battle":Saves.Snapshot.encode(ui.state)}
	ui.free()
	var loaded := Saves.unpack("slot1",Saves.pack(data))
	assert(loaded.battle.units[1].master_id=="master_17")
	var session := Battle.Session.new(Saves.Snapshot.decode(loaded.battle))
	var recorder := Replay.new(session)
	var actor: int = session.advance().actor
	assert(recorder.submit({"actor":actor,"kind":"wait"}).ok)
	var replay := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
	assert(replay.ok and replay.state.units[1].master_id=="master_17")
	assert(snapshot(replay.state)==snapshot(session.state))
	loaded.battle.units[1].master_id = "master_99"
	return Saves.Snapshot.decode(loaded.battle)==null

func test_skirmish_roster_order() -> bool:
	var state := battle()
	assert(state.setup_skirmish(state.board,1,B.masters.master_00,B.masters.master_17))
	var saved := Saves.pack({"progress":{},"map_index":0,"cpu":[false,true],"selected":[0,1],
		"battle":Saves.Snapshot.encode(state)})
	assert(Saves.unpack("slot1",saved).is_empty())
	var roster := Battle.Style.Pack.skirmish_ids
	roster.assign(["master_01","master_00","master_17"])
	var loaded := Saves.unpack("slot1",saved)
	roster.assign(["master_00","master_01"])
	return loaded.selected==[1,2]
