extends "fixture.gd"

# A theme can add masters after master_16 (tests/added_master/balance):
# master_17 is a campaign-only opponent marked "skirmish": false, and
# master_18 joins the free-battle roster after the built-in masters.

const Battle = preload("../game/battle/battle.gd")
const Saves = preload("../game/saves.gd")
const Session = preload("../core/battle_session.gd")
const Replay = preload("../core/battle_replay.gd")
const Pack = preload("../game/theme_pack.gd")
const ADDED := "res://tests/added_master/balance"

# Loads the added masters, runs body, then restores the theme's own tables.
func with_added(body: Callable) -> bool:
	var error := B.load_balance(ADDED)
	assert(error.is_empty(),error)
	var previous := Battle.Campaign.masters
	Battle.Campaign.masters = Pack.records("masters")
	var ok: bool = body.call()
	Battle.Campaign.masters = previous
	return ok and B.load_balance(Pack.path(Pack.id,"balance")).is_empty()

func test_added_masters_load_in_order() -> bool:
	var before := B.fingerprint()
	return with_added(func() -> bool:
		var ids := B.masters.keys()
		assert(ids.slice(-3)==["master_16","master_17","master_18"])
		assert(B.masters.master_17.class_id=="class_05" and B.masters.master_17.skills==["spell_rise","spell_burst"])
		assert(not B.masters.master_16.has("skirmish") and B.masters.master_17.skirmish==false)
		var added := B.fingerprint()
		# The fingerprint covers the new rows, and the same files give the same result.
		assert(added!=before and B.load_balance(ADDED).is_empty() and B.fingerprint()==added)
		var record: Dictionary = Battle.Campaign.masters.master_17
		return record.class_id=="class_05" and record.name.zh=="master_17")

func balance_error(rows: Array) -> String:
	var folder := "user://added_master_check"
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(folder.path_join("masters.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(rows))
	file.close()
	var error := B.load_balance(folder)
	DirAccess.remove_absolute(folder.path_join("masters.json"))
	DirAccess.remove_absolute(folder)
	return error

func test_added_master_validation() -> bool:
	var row := {"id":"master_17","class_id":"class_05","creatures":["earth_1"],"skills":[]}
	assert(balance_error([row]).is_empty())
	for id: Variant in ["hero","advisor","narrator","earth_1","spell_rise","class_05","bad id",17]:
		assert(not balance_error([row.merged({"id":id},true)]).is_empty(),str(id))
	for field: String in ["class_id","creatures","skills"]:
		var partial := row.duplicate()
		partial.erase(field)
		assert(balance_error([partial]).contains("requires"))
	assert(balance_error([row.merged({"class_id":"class_99"},true)]).contains("class_id"))
	assert(balance_error([row.merged({"creatures":["nobody"]},true)]).contains("creatures"))
	assert(balance_error([row.merged({"skirmish":"no"},true)]).contains("skirmish"))
	assert(balance_error([row.merged({"portrait":"x"},true)]).contains("unsupported"))
	assert(balance_error([row,row]).contains("duplicate"))
	# Built-in masters can also leave the free-battle roster.
	assert(balance_error([{"id":"master_03","skirmish":false}]).is_empty())
	return B.load_balance(Pack.path(Pack.id,"balance")).is_empty()

func test_skirmish_roster_hides_masters() -> bool:
	return with_added(func() -> bool:
		var listed: Variant = Pack.manifest.get("skirmish_masters")
		Pack.manifest.erase("skirmish_masters")
		var roster := Pack.skirmish_roster()
		var ui := Battle.new()
		ui.size = Vector2(1280,720)
		ui._ready()
		var shown: Array = ui.masters.map(func(m: Dictionary) -> String: return m.id)
		ui.free()
		if listed!=null:
			Pack.manifest.skirmish_masters = listed
		assert(roster==shown and "master_18" in roster and not "master_17" in roster)
		# Hidden masters sit after the built-in ones, so earlier save indices keep their master.
		return roster.find("master_16")==16 and roster.back()=="master_18")

func test_added_master_as_campaign_opponent() -> bool:
	return with_added(func() -> bool:
		var stage: Dictionary = Battle.Campaign.stages[0]
		var opponent: String = stage.opponent_id
		var creatures: Variant = stage.get("opponent_creatures")
		stage.opponent_id = "master_17"
		stage.erase("opponent_creatures")
		var valid := Battle.Campaign.validation_error().is_empty()
		var ui := Battle.new()
		ui.size = Vector2(1280,720)
		ui.campaign = Battle.Campaign.new()
		ui.campaign.start("female","Test","class_04")
		ui._ready()
		var s := ui.state
		var foe: Unit = s.units[1]
		var staged: bool = ui.names[1].id=="master_17" and foe.id=="class_05" and foe.species==["earth_1","water_1"] and foe.skills==["spell_rise","spell_burst"]
		# Save, load and keep playing from the loaded state.
		var payload := {"progress":ui.campaign.progress,"stage":0,"stage_id":stage.id,"cpu":[false,true],
			"selected":[0,1],"map_index":0,"battle":Saves.Snapshot.encode(s)}
		var loaded := Saves.unpack("slot1",Saves.pack(payload))
		if loaded.is_empty():
			ui.free()
			stage.opponent_id = opponent
			if creatures!=null:
				stage.opponent_creatures = creatures
			return false
		var resumed := Battle.new()
		resumed.size = Vector2(1280,720)
		resumed.campaign = ui.campaign
		resumed.resume_data = loaded.get("battle",{})
		resumed._ready()
		var same: bool = not loaded.is_empty() and resumed.state!=null and snapshot(resumed.state)==snapshot(s)
		var copy := Saves.Snapshot.decode(loaded.battle)
		var session := Session.new(copy)
		var recorder := Replay.new(session)
		var turn := session.advance()
		var played: bool = recorder.submit({"actor":turn.actor,"kind":"wait","facing":copy.units[turn.actor].facing}).ok
		var replay := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
		ui.free()
		resumed.free()
		stage.opponent_id = opponent
		if creatures!=null:
			stage.opponent_creatures = creatures
		return valid and staged and same and played and replay.ok and snapshot(replay.state)==snapshot(copy))
