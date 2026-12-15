extends RefCounted

const Board = preload("../core/battle_map.gd")
const Style = preload("battle/skin.gd")
static var maps: Array = Style.Pack.array("skirmish.json")
static var stages: Array = Style.Pack.array("campaign.json")
static var masters: Dictionary = Style.Pack.records("masters")
static var defaults: Dictionary = Style.Pack.dictionary("protagonist.json").get("default_name",{})

var progress: Dictionary = {}
var selected: int = 0

static func default_name(gender: String, lang: String) -> String:
	return defaults.get(gender,masters.master_00.name)[lang]

func start(gender: String, hero_name: String, job: String) -> void:
	selected = 0
	progress = {"gender":gender,"name":hero_name,"class_id":job,"cleared":0,
		"unlocked":masters.master_00.creatures.duplicate()}

func art_id() -> String:
	return Style.hero_id(progress.gender,progress.class_id)

func hero() -> Dictionary:
	var record: Dictionary = masters.master_00.duplicate(true)
	record.name = {"zh":progress.name,"en":progress.name}
	record.class_id = progress.class_id
	record.art_id = art_id()
	record.creatures = progress.unlocked.duplicate()
	return record

func select(index: int) -> bool:
	if index<0 or index>progress.cleared or index>=stages.size():
		return false
	selected = index
	return true

func complete(index: int) -> Array:
	var added: Array = []
	if index != progress.cleared or index >= stages.size():
		return added
	for id: String in stages[index].unlock_creatures:
		if id not in progress.unlocked:
			progress.unlocked.append(id)
			added.append(id)
	progress.cleared += 1
	selected = progress.cleared
	return added

func speaker_name(id: String, lang: String) -> String:
	if id=="hero":
		return progress.name
	if masters.has(id):
		return masters[id].name[lang]
	return Style.terms["advisor" if id=="advisor" else "narrator"][lang]

func face_art(id: String) -> Texture2D:
	match id:
		"narrator":
			return null
		"advisor":
			return Style.art(Style.config.advisor+"tip")
		"hero":
			return Style.art(art_id(),"portraits")
	return Style.art(id,"portraits")

func dialogue(index: int) -> Dictionary:
	return Style.Pack.dictionary("dialogue/%s.json" % stages[index].id)

func localized(entries: Array, lang: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Variant in entries:
		if not entry is Dictionary or not entry.get("speaker") is String or not entry.get("text") is Dictionary:
			continue
		var line: Variant = entry.text.get(lang)
		if line is String and not line.is_empty():
			result.append({"speaker":entry.speaker,"text":substitute(line)})
	return result

func lines(index: int, phase: String, lang: String) -> Array[Dictionary]:
	var result := localized(dialogue(index).get(phase,[]),lang)
	if result.is_empty():
		result.append({"speaker":"hero","text":substitute(Style.terms[phase][lang])})
	return result

func substitute(line: String) -> String:
	return line.replace("{hero}",progress.name)

func player(stage: Dictionary) -> Dictionary:
	var id: String = stage.get("player_master","hero")
	return hero() if id=="hero" else masters[id]

func board_for(stage: Dictionary, fallback: String) -> Board:
	var board := Board.new()
	var path := Style.Pack.resolve("maps/%s.json" % stage.id)
	if FileAccess.file_exists(path):
		board.read(path)
	else:
		board.read(Style.Pack.resolve("maps/%s.json" % fallback))
		var features: Dictionary = stage.get("map_features",{})
		var lighting: String = features.get("lighting","outdoor")
		board.lighting = lighting if lighting.begins_with("indoor_") else "outdoor"
		var time: String = features.get("start_time","")
		if time.contains(":"):
			board.start_time = time.get_slice(":",0).to_int()*60+time.get_slice(":",1).to_int()
		board.day_cycle_hours = features.get("day_cycle_hours",24)
	return board
