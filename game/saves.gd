extends RefCounted

const B = preload("../core/balance.gd")
const Snapshot = preload("../core/battle_save.gd")
const Campaign = preload("campaign.gd")
const Pack = preload("theme_pack.gd")
const OPTIONS := {"lang":"zh","compact":false,"speed":1,"fullscreen":false,"master_volume":100,"ui_volume":80,"mute":false,"music":80,"effects":80,"instant":false,"click_attack":false,"depth":true,"decor":2}
const SLOTS := ["auto","slot1","slot2","slot3"]

# "save_namespace" in pack.json fixes a pack's save file names, whether it is
# the base pack (an exported game) or not (development). Without it the base
# pack keeps the plain names and other packs use their ID. Files under other
# names are never read, moved or overwritten.
const NAMESPACE := "^[a-z0-9][a-z0-9_-]{0,31}$"

static func save_prefix(manifest: Dictionary, pack_id: String, is_base: bool) -> String:
	var chosen: Variant = manifest.get("save_namespace")
	if chosen is String and RegEx.create_from_string(NAMESPACE).search(chosen):
		return chosen+"-"
	if chosen!=null:
		push_warning("pack.json save_namespace must be 1 to 32 lower-case letters, digits, _ or -, ignoring it")
	return "" if is_base else pack_id+"-"

static func slot_path(slot: String) -> String:
	var prefix := "" if slot=="settings" else save_prefix(Pack.manifest,Pack.id,Pack.id==Pack.default_id)
	return "user://%s%s.json" % [prefix,slot]

static func read(slot: String, errors: Dictionary = {}) -> Dictionary:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		errors.erase(slot)
		return {}
	return unpack(slot,FileAccess.get_file_as_string(path),errors)

static func unpack(slot: String, source: String, errors: Dictionary = {}) -> Dictionary:
	errors[slot] = "invalid_save"
	var parser := JSON.new()
	if parser.parse(source) != OK or not parser.data is Dictionary:
		return {}
	var data: Dictionary = B.integers(parser.data)
	if not data.get("version") is int:
		return {}
	if data.version != 1:
		errors[slot] = "unsupported_save"
		return {}
	if not data.get("payload") is Dictionary:
		return {}
	if slot != "settings" and data.has("balance_hash") and (not data.balance_hash is String or data.balance_hash != B.fingerprint()):
		errors[slot] = "balance_mismatch"
		return {}
	var payload: Dictionary = data.payload
	if slot!="settings" and payload.get("progress") is Dictionary and not payload.progress.is_empty():
		if not restore_stage(payload):
			return {}
	if not valid_payload(payload,slot):
		return {}
	errors.erase(slot)
	return payload

static func restore_stage(payload: Dictionary) -> bool:
	var progress: Dictionary = payload.progress
	if not payload.has("stage_id"):
		# Version 1 originally only stored offsets in the active campaign.
		if progress.has("cleared_ids") or progress.has("next_id") or not Snapshot.between(progress.get("cleared"),0,Campaign.stages.size()):
			return false
		if not Snapshot.between(payload.get("stage"),0,progress.cleared):
			return false
		progress.cleared_ids = []
		for i: int in progress.cleared:
			progress.cleared_ids.append(Campaign.stages[i].id)
		progress.next_id = Campaign.next_id(progress)
		return clean_story(progress)
	if not payload.stage_id is String or not progress.get("cleared_ids") is Array or not progress.get("next_id") is String:
		return false
	# A completed campaign may have acquired more stages since the last save.
	if not clean_story(progress):
		return false
	if progress.next_id=="" and progress.cleared_ids.size()+progress.get("skipped_ids",[]).size()<Campaign.stages.size():
		progress.next_id = Campaign.next_id(progress)
		if payload.stage_id=="" and not payload.has("battle"):
			payload.stage_id = progress.next_id
	payload.stage = Campaign.stage_index(payload.stage_id)
	payload.erase("stage_id")
	return true

# A flag the theme no longer declares, or whose type changed, is dropped with a
# warning: flags come and go between releases more often than stages.
static func clean_story(progress: Dictionary) -> bool:
	var stored: Variant = progress.get("flags",{})
	if not stored is Dictionary:
		return false
	for key: Variant in stored.keys():
		if not Campaign.flags.has(key) or typeof(stored[key])!=typeof(Campaign.flags[key]):
			push_warning("Save flag %s is not declared in story.json with that type, ignoring it" % str(key))
			stored.erase(key)
		elif stored[key]==Campaign.flags[key]:
			stored.erase(key)
	# A story collectible (#86) the theme no longer has is dropped the same way.
	var collected: Variant = progress.get("collected",{})
	if not collected is Dictionary:
		return false
	var known := Campaign.catalog()
	for id: Variant in collected.keys():
		if not known.has(id) or not collected[id] is String or Campaign.stage_index(collected[id]) not in range(Campaign.stages.size()):
			push_warning("Save collectible %s is not in this theme, ignoring it" % str(id))
			collected.erase(id)
	return true

static func valid_story(progress: Dictionary, seen: Dictionary) -> bool:
	var stored: Variant = progress.get("flags",{})
	if not stored is Dictionary:
		return false
	for key: Variant in stored:
		if not Campaign.flags.has(key) or typeof(stored[key])!=typeof(Campaign.flags[key]):
			return false
	var collected: Variant = progress.get("collected",{})
	if not collected is Dictionary:
		return false
	var known := Campaign.catalog()
	for id: Variant in collected:
		if not known.has(id) or not collected[id] is String or Campaign.stage_index(collected[id]) not in range(Campaign.stages.size()):
			return false
	var outcomes: Variant = progress.get("outcomes",{})
	if not outcomes is Dictionary:
		return false
	for id: Variant in outcomes:
		if not id is String or id=="" or Campaign.stage_index(id)<0 or outcomes[id] not in Campaign.OUTCOMES:
			return false
	var skipped: Variant = progress.get("skipped_ids",[])
	if not skipped is Array:
		return false
	for id: Variant in skipped:
		if not id is String or id=="" or seen.has(id) or Campaign.stage_index(id)<0:
			return false
		seen[id] = false
	return true

static func valid_stage(payload: Dictionary) -> bool:
	var progress: Dictionary = payload.progress
	if not progress.get("cleared_ids") is Array or not progress.get("cleared") is int or progress.cleared_ids.size()!=progress.cleared:
		return false
	var seen := {}
	for id: Variant in progress.cleared_ids:
		if not id is String or id=="" or seen.has(id) or Campaign.stage_index(id)<0:
			return false
		seen[id] = true
	var cleared := seen.duplicate()
	if not valid_story(progress,seen):
		return false
	if not progress.get("next_id") is String or seen.has(progress.next_id) or Campaign.stage_index(progress.next_id)<0:
		return false
	var done: bool = seen.size()==Campaign.stages.size()
	if done!=(progress.next_id=="") or not Snapshot.between(payload.get("stage"),0,Campaign.stages.size()):
		return false
	if progress.has("ending") and not Campaign.endings().any(func(choice: Dictionary) -> bool: return choice.id==progress.ending):
		return false
	if payload.stage==Campaign.stages.size():
		return done and not payload.has("battle")
	var selected: String = Campaign.stages[payload.stage].id
	return selected==progress.next_id or cleared.has(selected)

static func valid_settings(payload: Dictionary) -> bool:
	for key: String in payload:
		var value: Variant = payload[key]
		if not OPTIONS.has(key) or typeof(value) != typeof(OPTIONS[key]):
			return false
		if key == "lang" and value not in Pack.terms.title:
			return false
		if key == "speed" and value not in [1,2,4]:
			return false
		if key == "decor" and value not in [0,1,2]:
			return false
		if value is int and not Snapshot.between(value,0,100):
			return false
	return true

static func valid_payload(payload: Dictionary, slot: String = "") -> bool:
	if slot == "settings":
		return valid_settings(payload)
	if not payload.get("progress") is Dictionary:
		return false
	var progress: Dictionary = payload.progress
	if not progress.is_empty():
		if not progress.get("name") is String or progress.get("gender") not in ["male","female"]:
			return false
		if not B.classes.has(progress.get("class_id")) or not B.roster_error(progress.get("unlocked")).is_empty():
			return false
		if not valid_stage(payload):
			return false
	if not payload.has("battle"):
		return not progress.is_empty()
	if not Snapshot.pair(payload.get("cpu")) or not Snapshot.pair(payload.get("selected")):
		return false
	var roster: Array = Pack.skirmish_ids
	for side: int in 2:
		if not payload.cpu[side] is bool or not payload.selected[side] is int:
			return false
	if not Snapshot.between(payload.get("map_index"),0,Campaign.maps.size()-1) or not payload.battle is Dictionary:
		return false
	var fired: Variant = payload.battle.get("dialogue_fired",[])
	if not fired is Array:
		return false
	var seen := {}
	for id: Variant in fired:
		if not id is String or id.strip_edges().is_empty() or seen.has(id):
			return false
		seen[id] = true
	var state := Snapshot.decode(payload.battle)
	if not state or state.winner != Snapshot.State.ONGOING:
		return false
	for side: int in 2:
		var id := state.units[side].master_id
		if not id.is_empty():
			if progress.is_empty():
				payload.selected[side] = roster.find(id)
			else:
				var stage: Dictionary = Campaign.stages[payload.stage]
				if id != (stage.opponent_id if side==1 else stage.get("player_master","hero")):
					return false
		if not Snapshot.between(payload.selected[side],0,roster.size()-1):
			return false
	return true

static func pack(payload: Dictionary) -> String:
	var record := {"version":1,"payload":payload}
	if payload.has("progress"):
		record.balance_hash = B.fingerprint()
		if payload.progress is Dictionary and payload.progress.has("cleared_ids") and Snapshot.between(payload.get("stage"),0,Campaign.stages.size()):
			record.payload = payload.duplicate()
			record.payload.stage_id = "" if payload.stage==Campaign.stages.size() else Campaign.stages[payload.stage].id
			record.payload.erase("stage")
	return JSON.stringify(record)

static func write(slot: String, payload: Dictionary) -> bool:
	return write_file(slot_path(slot),slot,payload)

static func write_file(path: String, slot: String, payload: Dictionary) -> bool:
	if not valid_payload(payload,slot):
		return false
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not file:
		return false
	var ok := file.store_string(pack(payload))
	file.close()
	return ok and DirAccess.rename_absolute(path+".tmp",path)==OK
