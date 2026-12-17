extends RefCounted

const B = preload("../core/balance.gd")
const Board = preload("../core/battle_map.gd")
const Style = preload("battle/skin.gd")
static var maps: Array = Style.Pack.array("skirmish.json")
static var stages: Array = read_stages()
static var masters: Dictionary = Style.Pack.records("masters")
static var defaults: Dictionary = Style.Pack.dictionary("protagonist.json").get("default_name",{})

var progress: Dictionary = {}
var selected: int = 0

static func read_stages() -> Array:
	var data: Variant = Style.Pack.json_at(Style.Pack.resolve("campaign.json"))
	Style.Pack.fill_languages(data)
	return B.integers(data) if data is Array else []

static func adjustment_error(stage: Dictionary) -> String:
	for key: String in ["player_adjustment","opponent_adjustment"]:
		if stage.has(key):
			var value: Variant = B.integers(stage[key])
			if not value is int or B.adjustment(value)<0:
				return "%s.%s must be an integer from 0 to 39" % [stage.id,key]
	return ""

static func translated(value: Variant) -> bool:
	for lang: String in ["zh","en"]:
		if not value is Dictionary or not value.get(lang) is String or value[lang].strip_edges().is_empty():
			return false
	return true

static func validation_error() -> String:
	if stages.is_empty():
		return "campaign.json must be a nonempty array of stages"
	var seen := {}
	var items := {}
	for i: int in stages.size():
		var stage: Variant = stages[i]
		var path := "campaign.json[%d]" % i
		if not stage is Dictionary or not stage.get("id") is String or stage.id.strip_edges().is_empty() or seen.has(stage.id) or Style.Pack.path(Style.Pack.id,stage.id).is_empty():
			return path+".id missing, invalid or duplicated"
		seen[stage.id] = true
		path += " "+stage.id+"."
		for key: String in ["name","victory_condition"]:
			if not translated(stage.get(key)):
				return path+key+" requires zh and en text"
		if not masters.has(stage.get("opponent_id")):
			return path+"opponent_id unknown"
		if not panel_speaker(stage_advisor(stage)):
			return path+"advisor must be null, hero, advisor or a master ID"
		var tips_problem := tips_error(stage.get("tips",{}))
		if not tips_problem.is_empty():
			return path+"tips"+tips_problem
		if stage.get("player_master","hero")!="hero" and not masters.has(stage.player_master):
			return path+"player_master unknown"
		for key: String in ["unlock_creatures","player_creatures","opponent_creatures"]:
			if key=="unlock_creatures" or stage.has(key):
				var error := B.roster_error(stage.get(key))
				if not error.is_empty():
					return path+key+" "+error
		var problem := adjustment_error(stage)
		if not problem.is_empty():
			return "campaign.json "+problem
		if not stage.get("dialogue_background","") is String:
			return path+"dialogue_background must name a UI picture"
		for key: String in ["reinforcements","collectibles","endings"]:
			if not stage.get(key,[]) is Array:
				return path+key+" must be an array"
		for group: Variant in stage.get("reinforcements",[]):
			if not group is Dictionary or not B.creatures.has(group.get("creature")):
				return path+"reinforcements requires a known creature"
			if not group.get("count") is int or group.count<1:
				return path+"reinforcements count must be a positive integer"
		var features: Variant = stage.get("map_features",{})
		if not features is Dictionary or not features.get("lighting","") is String or not features.get("start_time","") is String or not features.get("day_cycle_hours",24) is int:
			return path+"map_features invalid lighting, start_time or day_cycle_hours"
		for item: Variant in stage.get("collectibles",[]):
			if not item is Dictionary or not B.creatures.has(item.get("creature")) or items.has(item.creature):
				return path+"collectibles requires a unique creature ID"
			if not translated(item.get("name")) or not translated(item.get("description")):
				return path+"collectibles requires translated name and description"
			if not item.get("image") is String or item.image.ends_with(".json") or Style.Pack.asset("ui",item.image).is_empty():
				return path+"collectibles image missing"
			items[item.creature] = true
		var choices := {}
		for ending: Variant in stage.get("endings",[]):
			if i!=stages.size()-1:
				return path+"endings must be on the final stage"
			if not ending is Dictionary or not ending.get("id") is String or ending.id.strip_edges().is_empty() or choices.has(ending.id):
				return path+"endings requires a unique ID"
			choices[ending.id] = true
			if not translated(ending.get("name")) or not ending.get("lines") is Array or ending.lines.is_empty():
				return path+"endings requires a translated name and dialogue lines"
			for entry: Variant in ending.lines:
				if not entry is Dictionary or not translated(entry.get("text")) or (entry.get("speaker") not in ["hero","advisor","narrator"] and not masters.has(entry.get("speaker"))):
					return path+"endings has an invalid speaker or text"
	return ""

static func stage_index(id: String) -> int:
	if id=="":
		return stages.size()
	for i: int in stages.size():
		if stages[i].id==id:
			return i
	return -1

static func next_id(cleared_ids: Array) -> String:
	for stage: Dictionary in stages:
		if stage.id not in cleared_ids:
			return stage.id
	return ""

static func default_name(gender: String, lang: String) -> String:
	var names: Dictionary = defaults.get(gender,masters.master_00.name)
	return names.get(lang,names.en)

func start(gender: String, hero_name: String, job: String) -> void:
	selected = 0
	progress = {"gender":gender,"name":hero_name,"class_id":job,"cleared":0,
		"cleared_ids":[],"next_id":stages[0].id,"unlocked":masters.master_00.creatures.duplicate()}

func art_id() -> String:
	return Style.hero_id(progress.gender,progress.class_id)

func hero() -> Dictionary:
	var record: Dictionary = masters.master_00.duplicate(true)
	for lang: String in Style.terms.title:
		record.name[lang] = progress.name
	record.class_id = progress.class_id
	record.art_id = art_id()
	record.creatures = progress.unlocked.duplicate()
	return record

func available(index: int) -> bool:
	return index>=0 and index<stages.size() and (stages[index].id==progress.next_id or stages[index].id in progress.cleared_ids)

func select(index: int) -> bool:
	if not available(index):
		return false
	selected = index
	return true

func complete(index: int) -> Array:
	var added: Array = []
	if index<0 or index>=stages.size() or stages[index].id!=progress.next_id:
		return added
	for id: String in stages[index].unlock_creatures:
		if id not in progress.unlocked:
			progress.unlocked.append(id)
			added.append(id)
	progress.cleared_ids.append(stages[index].id)
	progress.cleared = progress.cleared_ids.size()
	progress.next_id = next_id(progress.cleared_ids)
	selected = stage_index(progress.next_id)
	return added

func collection() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for id: String in progress.cleared_ids:
		var stage: Dictionary = stages[stage_index(id)]
		for item: Dictionary in stage.get("collectibles",[]):
			items.append(item.merged({"stage":stage.name},true))
	return items

static func endings() -> Array:
	return stages[-1].get("endings",[])

func speaker_name(id: String, lang: String, alias: Variant = {}) -> String:
	if alias is Dictionary and alias.get(lang) is String and not alias[lang].is_empty():
		return alias[lang]
	if id=="hero":
		return progress.name
	if masters.has(id):
		return masters[id].name[lang]
	return Style.terms["advisor" if id=="advisor" else "narrator"][lang]

# A line's portrait variant reads <speaker>_<variant>.png beside the usual
# portrait (for the advisor, <advisor prefix><variant>.png beside its moods),
# falling back to the usual portrait when the theme has no such picture.
func face_art(id: String, variant: Variant = "") -> Texture2D:
	var group := "portraits"
	var name := id
	match id:
		"narrator":
			return null
		"advisor":
			group = "ui"
			name = Style.config.advisor+"tip"
		"hero":
			name = art_id()
	if variant is String and portrait_variant(variant):
		var styled: String = Style.config.advisor+variant if id=="advisor" else name+"_"+variant
		if not Style.Pack.asset(group,styled).is_empty():
			return Style.art(styled,group)
	return Style.art(name,group)

# The advisor panel's picture for a mood (calm, tip, warn). The advisor keeps
# its mood pictures; another speaker shows its avatar, or <avatar>_<mood>.png.
func panel_art(id: String, mood: String) -> Texture2D:
	if id=="advisor":
		return Style.art(Style.config.advisor+mood)
	var name := art_id() if id=="hero" else id
	if not Style.Pack.asset("avatars",name+"_"+mood).is_empty():
		return Style.art(name+"_"+mood,"avatars")
	return Style.art(name,"avatars")

static func portrait_variant(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length()>32:
		return false
	for c: String in value:
		if not (c>="a" and c<="z" or c>="0" and c<="9" or c=="_"):
			return false
	return true

# Who fills the battle's advisor panel on this stage: "advisor" unless the
# stage names another speaker, or null when the stage hides the panel.
static func stage_advisor(stage: Dictionary) -> Variant:
	return stage.get("advisor","advisor")

# One advisor tip for a stage: its own "tips" entry replaces the terms.json
# entry of the same key; every other key keeps the terms.json line.
static func stage_tip(stage: Dictionary, key: String) -> Variant:
	var own: Dictionary = stage.get("tips",{})
	return own[key] if own.has(key) else Style.terms.tips[key]

# A stage's "tips" must only replace existing terms.json tips, keep the same
# languages, list lengths and format placeholders, so every caller still works.
static func tips_error(tips: Variant) -> String:
	if not tips is Dictionary:
		return " must be an object"
	for key: Variant in tips:
		if not key is String or not Style.terms.tips.has(key):
			return " key %s is not a terms.json tip"%[key]
		var base: Dictionary = Style.terms.tips[key]
		var value: Variant = tips[key]
		if not value is Dictionary or value.keys().size()!=base.size() or base.keys().any(func(lang: String) -> bool: return not value.has(lang)):
			return ".%s must have exactly the languages %s"%[key,", ".join(base.keys())]
		for lang: String in base:
			var problem := tip_text_error(base[lang],value[lang])
			if not problem.is_empty():
				return ".%s.%s %s"%[key,lang,problem]
	return ""

static func tip_text_error(base: Variant, value: Variant) -> String:
	if base is Array:
		if not value is Array or value.size()!=base.size():
			return "must be a list of %d lines"%base.size()
		for i: int in base.size():
			var problem := tip_text_error(base[i],value[i])
			if not problem.is_empty():
				return "[%d] %s"%[i,problem]
		return ""
	if not value is String or value.strip_edges().is_empty():
		return "must be nonempty text"
	if placeholders(value)!=placeholders(base):
		return "must keep the placeholders %s"%" ".join(placeholders(base))
	return ""

# Format placeholders such as %s or %+d, in order; a literal %% is skipped.
static func placeholders(text: String) -> PackedStringArray:
	var found := PackedStringArray()
	var regex := RegEx.create_from_string("%%|%[-+ 0#*]*[0-9]*(?:\\.[0-9*]+)?[sdcxXfov]")
	for hit: RegExMatch in regex.search_all(text):
		if hit.get_string()!="%%":
			found.append(hit.get_string())
	return found

static func panel_speaker(value: Variant) -> bool:
	return value==null or value is String and (value in ["hero","advisor"] or masters.has(value))

func dialogue(index: int) -> Dictionary:
	return Style.Pack.dictionary("dialogue/%s.json" % stages[index].id)

func localized(entries: Array, lang: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Variant in entries:
		if not entry is Dictionary or not entry.get("speaker") is String or not entry.get("text") is Dictionary:
			continue
		var line: Variant = entry.text.get(lang,entry.text.get("en"))
		if line is String and not line.is_empty():
			var row := {"speaker":entry.speaker,"text":substitute(line)}
			if entry.has("speaker_alias"):
				row.speaker_alias = entry.speaker_alias
			if entry.has("portrait"):
				row.portrait = entry.portrait
			result.append(row)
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

# The board a stage plays on, in its battle and its scenes alike: its own map,
# or the skirmish map at its index when it has none.
func stage_board(index: int) -> Board:
	return board_for(stages[index],maps[index%maps.size()])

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
