extends RefCounted

const B = preload("../core/balance.gd")
const Snapshot = preload("../core/battle_save.gd")
const Campaign = preload("campaign.gd")
const Pack = preload("theme_pack.gd")
const OPTIONS := {"lang":"zh","compact":false,"speed":1,"fullscreen":false,"master_volume":100,"ui_volume":80,"mute":false,"music":80,"effects":80,"instant":false,"click_attack":false,"depth":true}
const SLOTS := ["auto","slot1","slot2","slot3"]

static func slot_path(slot: String) -> String:
	var prefix := "" if slot=="settings" or Pack.id==Pack.default_id else Pack.id+"-"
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
	var payload: Dictionary = data.payload
	if not valid_payload(payload,slot):
		return {}
	errors.erase(slot)
	return payload

static func valid_settings(payload: Dictionary) -> bool:
	for key: String in payload:
		var value: Variant = payload[key]
		if not OPTIONS.has(key) or typeof(value) != typeof(OPTIONS[key]):
			return false
		if key == "lang" and value not in ["zh","en"]:
			return false
		if key == "speed" and value not in [1,2,4]:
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
		if not Snapshot.between(progress.get("cleared"),0,Campaign.stages.size()) or not Snapshot.between(payload.get("stage"),0,progress.cleared):
			return false
		# Completing the last stage leaves the stage picker one past the last index.
		if payload.has("battle") and payload.stage >= Campaign.stages.size():
			return false
	if not payload.has("battle"):
		return not progress.is_empty()
	if not Snapshot.pair(payload.get("cpu")) or not Snapshot.pair(payload.get("selected")):
		return false
	var roster: Array = Pack.manifest.get("skirmish_masters",Campaign.masters.keys())
	for side: int in 2:
		if not payload.cpu[side] is bool or not Snapshot.between(payload.selected[side],0,roster.size()-1):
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
	return state != null and state.winner == Snapshot.State.ONGOING

static func pack(payload: Dictionary) -> String:
	return JSON.stringify({"version":1,"payload":payload})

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
