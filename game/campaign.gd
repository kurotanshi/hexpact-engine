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

func lines(index: int, phase: String, lang: String) -> Array[Dictionary]:
	var stage: Dictionary = stages[index]
	var script_data := Style.Pack.dictionary("dialogue/%s.json" % stage.id)
	var result: Array[Dictionary] = []
	for entry: Dictionary in script_data.get(phase,[]):
		var line: String = entry.text.get(lang,"")
		if not line.is_empty():
			result.append({"speaker":entry.speaker,"text":substitute(line)})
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
