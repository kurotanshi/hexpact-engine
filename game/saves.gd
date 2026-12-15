extends RefCounted

const B = preload("../core/balance.gd")
const OPTIONS := {"lang":"zh","compact":false,"speed":1,"fullscreen":false,"master_volume":100,"ui_volume":80,"mute":false,"music":80,"effects":80,"instant":false,"click_attack":false,"depth":true}
const SLOTS := ["auto","slot1","slot2","slot3"]

static func slot_path(slot: String) -> String:
	const Pack = preload("theme_pack.gd")
	var prefix := "" if slot=="settings" or Pack.id==Pack.default_id else Pack.id+"-"
	return "user://%s%s.json" % [prefix,slot]

static func read(slot: String) -> Dictionary:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	return unpack(slot,FileAccess.get_file_as_string(path))

static func unpack(slot: String, source: String) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(source) != OK or not parser.data is Dictionary:
		return {}
	var data: Dictionary = B.integers(parser.data)
	if data.get("version")!=1 or not data.get("payload") is Dictionary:
		return {}
	var payload: Dictionary = data.payload
	if slot=="settings":
		return payload
	if not payload.get("progress") is Dictionary:
		return {}
	if payload.progress.is_empty():
		if not payload.has("battle"):
			return {}
	elif not payload.has("stage") or not payload.progress.has_all(["name","gender","class_id","unlocked","cleared"]):
		return {}
	if payload.has("battle") and not payload.has_all(["cpu","selected","map_index"]):
		return {}
	return payload

static func pack(payload: Dictionary) -> String:
	return JSON.stringify({"version":1,"payload":payload})

static func write(slot: String, payload: Dictionary) -> bool:
	var path := slot_path(slot)
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not file:
		return false
	var ok := file.store_string(pack(payload))
	file.close()
	return ok and DirAccess.rename_absolute(path+".tmp",path)==OK
