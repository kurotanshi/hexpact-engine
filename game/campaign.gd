extends RefCounted

const B = preload("../core/balance.gd")
const Board = preload("../core/battle_map.gd")
const State = preload("../core/battle_state.gd")
const Objectives = preload("../core/objectives.gd")
const Style = preload("battle/skin.gd")
static var maps: Array = Style.Pack.array("skirmish.json")
static var stages: Array = read_stages()
static var masters: Dictionary = Style.Pack.records("masters")
static var defaults: Dictionary = Style.Pack.dictionary("protagonist.json").get("default_name",{})

# Story state (#61): flags declared in story.json with their defaults.
static var flags: Dictionary = read_flags()
# Collectibles that only the story gives (#86), beside each stage's own.
static var story_collectibles: Variant = read_collectibles()
const OUTCOMES := ["won","lost"]

var progress: Dictionary = {}
var selected: int = 0
# The story as it will stand once a first win completes, so the post dialogue
# already sees that win's outcome and sets (#61). Empty otherwise.
var outlook: Dictionary = {}
# Dialogue choices made in this attempt at the selected stage (#81): those in
# the pre dialogue count once the stage is first won, those after it (post,
# defeat, post_defeat) at once. Lines after a choice already see both.
var chosen_before: Array = []
var chosen_after: Array = []
# Whether this attempt uses the stage's on_defeat.easier adjustments (#54).
var easier := false

# Sent when a line, option or battle dialogue unlocks something new (#86), so
# a theme can stage the moment: creature IDs and collectible records.
signal unlocked(creatures: Array, collectibles: Array)
const UNLOCK_KEYS := ["creatures","collectibles","notice"]

# A stage's optional on_defeat (#54). Without it a loss means a retry, as before.
const DEFEAT_KEYS := ["continue","must_lose","retry","easier","sets","unlock_creatures","collectibles"]
const ADJUSTMENTS := ["player_adjustment","opponent_adjustment"]

static func read_stages() -> Array:
	var data: Variant = Style.Pack.json_at(Style.Pack.resolve("campaign.json"))
	Style.Pack.fill_languages(data)
	return B.integers(data) if data is Array else []

# collectibles.json with every language of the theme filled in, like campaign.json.
static func read_collectibles() -> Variant:
	var data: Variant = Style.Pack.json_at(Style.Pack.resolve("collectibles.json"))
	Style.Pack.fill_languages(data)
	return B.integers(data)

static func read_flags() -> Dictionary:
	var data: Variant = B.integers(Style.Pack.dictionary("story.json"))
	return data.get("flags",{}) if data is Dictionary and data.get("flags") is Dictionary else {}

static func story_error() -> String:
	var data: Variant = B.integers(Style.Pack.dictionary("story.json"))
	if not data is Dictionary or not data.get("flags",{}) is Dictionary:
		return "story.json flags must be an object"
	for key: Variant in data.get("flags",{}):
		var value: Variant = data.flags[key]
		if not key is String or key.strip_edges().is_empty() or not (value is bool or value is int or value is String):
			return "story.json flags.%s must default to true/false, an integer or a string" % str(key)
	return ""

# A condition is {"flag","is"}, {"outcome","is"}, {"all":[...]}, {"any":[...]}
# or {"not":{...}}. Returns why it is invalid, or an empty string.
static func condition_error(condition: Variant) -> String:
	if not condition is Dictionary or condition.size() not in [1,2]:
		return " must be one condition object"
	if condition.has("flag") and condition.size()==2:
		if not flags.has(condition.flag):
			return " uses undeclared flag %s" % str(condition.flag)
		if not condition.has("is") or typeof(condition.is)!=typeof(flags[condition.flag]):
			return " flag %s needs is of the same type as its default" % condition.flag
		return ""
	if condition.has("outcome") and condition.size()==2:
		if not condition.outcome is String or stage_index(condition.outcome)<0 or condition.outcome=="":
			return " uses unknown stage %s" % str(condition.outcome)
		if condition.get("is") not in OUTCOMES:
			return " outcome is must be won or lost"
		return ""
	if condition.size()==1 and (condition.has("all") or condition.has("any")):
		var parts: Variant = condition.values()[0]
		if not parts is Array or parts.is_empty():
			return " all and any need a nonempty array"
		for part: Variant in parts:
			var problem := condition_error(part)
			if not problem.is_empty():
				return problem
		return ""
	if condition.size()==1 and condition.has("not"):
		return condition_error(condition["not"])
	return " must use flag, outcome, all, any or not"

static func holds(condition: Dictionary, state: Dictionary) -> bool:
	if condition.has("flag"):
		return state.get("flags",{}).get(condition.flag,flags.get(condition.flag))==condition.is
	if condition.has("outcome"):
		return state.get("outcomes",{}).get(condition.outcome,"")==condition.is
	if condition.has("all"):
		return condition.all.all(func(part: Dictionary) -> bool: return holds(part,state))
	if condition.has("any"):
		return condition.any.any(func(part: Dictionary) -> bool: return holds(part,state))
	return not holds(condition["not"],state)

# Effects are [{"flag","to"}, ...] with a value of the flag's declared type.
static func sets_error(effects: Variant) -> String:
	if not effects is Array:
		return " must be an array"
	for effect: Variant in effects:
		if not effect is Dictionary or effect.size()!=2 or not flags.has(effect.get("flag")) or not effect.has("to"):
			return " needs declared flags as {\"flag\", \"to\"}"
		if typeof(effect.to)!=typeof(flags[effect.flag]):
			return " flag %s needs a value of the same type as its default" % effect.flag
	return ""

# Saves keep only the flags that differ from their defaults.
static func apply(state: Dictionary, effects: Array) -> void:
	for effect: Dictionary in effects:
		var changed: Dictionary = state.get_or_add("flags",{})
		if effect.to==flags[effect.flag]:
			changed.erase(effect.flag)
		else:
			changed[effect.flag] = effect.to

# Where a stage, line, dialogue entry, team or ending may name its own requires.
static func gate_error(entry: Variant) -> String:
	if entry is Dictionary and entry.has("requires"):
		return condition_error(entry.requires)
	return ""

func allows(entry: Variant) -> bool:
	return not entry is Dictionary or not entry.has("requires") or holds(entry.requires,view())

# The story as lines see it now: the foreseen win, else the save, with the
# choices made so far in this attempt.
func view() -> Dictionary:
	var state := progress if outlook.is_empty() else outlook
	var later := chosen_after if not outlook.is_empty() else chosen_before+chosen_after
	if later.is_empty():
		return state
	state = state.duplicate(true)
	apply(state,later)
	return state

# A line's choices (#81): two or more is not required, but at least one must
# show whatever the flags say, so one option needs no requires.
static func choices_error(choices: Variant) -> String:
	if not choices is Array or choices.is_empty():
		return " must be a nonempty array"
	var open := false
	for choice: Variant in choices:
		if not choice is Dictionary or not translated(choice.get("text")):
			return " need text in zh and en"
		var problem := gate_error(choice)
		if not problem.is_empty():
			return " requires"+problem
		if choice.has("sets"):
			problem = sets_error(choice.sets)
			if not problem.is_empty():
				return " sets"+problem
		if choice.has("unlocks"):
			problem = unlocks_error(choice.unlocks)
			if not problem.is_empty():
				return " unlocks"+problem
		open = open or not choice.has("requires")
	if not open:
		return " need one option without requires"
	return ""

# The options a choice line shows now, in its order, with their text in lang.
func options(entry: Dictionary, lang: String) -> Array[Dictionary]:
	var shown: Array[Dictionary] = []
	var choices: Variant = entry.get("choices",[])
	for choice: Variant in (choices if choices is Array else []):
		choice = B.integers(choice)
		if choice is Dictionary and choice.get("text") is Dictionary and allows(choice):
			var words: Variant = choice.text.get(lang,choice.text.get("en"))
			shown.append({"text":substitute(str(words)),"sets":choice.get("sets",[]),"unlocks":choice.get("unlocks",{})})
	return shown

# Keeps a picked option's sets for this attempt.
func choose(phase: String, effects: Array) -> void:
	if phase=="pre":
		chosen_before.append_array(effects)
	else:
		chosen_after.append_array(effects)

func forget_choices() -> void:
	chosen_before.clear()
	chosen_after.clear()

# The dialogue phases around a battle. post_defeat plays when a loss moves the
# story on (#54).
const PHASES := ["pre","post","defeat","post_defeat"]

# Requires and sets in a stage's dialogue file and map, checked at startup.
static func stage_story_error(stage: Dictionary) -> String:
	var talk: Dictionary = Style.Pack.dictionary("dialogue/%s.json" % stage.id)
	for phase: String in PHASES:
		for line: Variant in talk.get(phase,[]):
			line = B.integers(line)
			var problem := gate_error(line)
			if not problem.is_empty():
				return "dialogue/%s.json %s requires%s" % [stage.id,phase,problem]
			if line is Dictionary and line.has("choices"):
				problem = choices_error(line.choices)
				if not problem.is_empty():
					return "dialogue/%s.json %s choices%s" % [stage.id,phase,problem]
			if line is Dictionary and line.has("unlocks"):
				problem = unlocks_error(line.unlocks)
				if not problem.is_empty():
					return "dialogue/%s.json %s unlocks%s" % [stage.id,phase,problem]
	var battle: Variant = talk.get("battle",[])
	for entry: Variant in (battle if battle is Array else []):
		entry = B.integers(entry)
		if not entry is Dictionary:
			continue
		var problem := gate_error(entry)
		if not problem.is_empty():
			return "dialogue/%s.json battle %s requires%s" % [stage.id,str(entry.get("id")),problem]
		if entry.has("sets"):
			problem = sets_error(entry.sets)
			if not problem.is_empty():
				return "dialogue/%s.json battle %s sets%s" % [stage.id,str(entry.get("id")),problem]
		if entry.has("unlocks"):
			problem = unlocks_error(entry.unlocks)
			if not problem.is_empty():
				return "dialogue/%s.json battle %s unlocks%s" % [stage.id,str(entry.get("id")),problem]
		for line: Variant in entry.get("lines",[]) if entry.get("lines") is Array else []:
			problem = gate_error(line)
			if not problem.is_empty():
				return "dialogue/%s.json battle %s requires%s" % [stage.id,str(entry.get("id")),problem]
			if line is Dictionary and line.has("choices"):
				return "dialogue/%s.json battle %s: choices are only for pre, post, defeat and post_defeat dialogue" % [stage.id,str(entry.get("id"))]
			if line is Dictionary and line.has("unlocks"):
				return "dialogue/%s.json battle %s: unlocks go on the entry, not its lines" % [stage.id,str(entry.get("id"))]
	var board: Variant = B.integers(Style.Pack.json_at(Style.Pack.resolve("maps/%s.json" % stage.id)))
	if board is Dictionary and board.get("third_parties") is Array:
		for team: Variant in board.third_parties:
			var problem := gate_error(team)
			if not problem.is_empty():
				return "maps/%s.json third_parties requires%s" % [stage.id,problem]
	return named_error(stage)

# Named third-party units per side, counting late arrivals. Fixed for now.
const NAMED_LIMIT := 5

# Named reinforcements (#62) in a stage map: valid teams, each character at
# most once, never a master of this stage, and at most NAMED_LIMIT a side.
static func named_error(stage: Dictionary) -> String:
	var path := Style.Pack.resolve("maps/%s.json" % stage.id)
	if not FileAccess.file_exists(path):
		return ""
	var board := Board.new()
	board.read(path)
	var problem := named_teams_error(stage,board.parties,board.size)
	return "" if problem.is_empty() else "maps/%s.json third_parties %s" % [stage.id,problem]

static func named_teams_error(stage: Dictionary, parties: Array, size: Vector2i) -> String:
	if parties.is_empty():
		return ""
	var teams: Variant = State.parse_teams(parties,0,size)
	if teams is String:
		return teams
	var player: String = stage.get("player_master","hero")
	var leaders := ["master_00" if player=="hero" else player,stage.get("opponent_id")]
	var characters := {}
	var species := {}
	var counts := {}
	for team: Dictionary in teams:
		for member: Dictionary in team.units:
			var named := B.named(member.creature)
			if member.has("as") and not named:
				return "%s: as needs a named creature" % member.creature
			if not named:
				continue
			var who: String = member.get("as",member.creature)
			if who in leaders:
				return "%s is a master in this stage" % who
			if characters.has(who) or species.has(member.creature):
				return "%s appears more than once" % who
			characters[who] = true
			species[member.creature] = true
			counts[team.allied] = counts.get(team.allied,0)+1
			if counts[team.allied]>NAMED_LIMIT:
				return "has more than %d named units on one side" % NAMED_LIMIT
	return ""

# A stage's own objectives as written, copied when they are an object; any
# other value is left for Objectives.error to report (#55).
static func stage_objectives(stage: Dictionary) -> Variant:
	var value: Variant = stage.get("objectives")
	return B.integers(value.duplicate(true)) if value is Dictionary else value

# A map file's objectives as written, in a one-item array, or [] without the
# key. Board.read drops a value that is no object, so the check reads the file.
static func map_objectives(path: String) -> Array:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not raw is Dictionary or not raw.has("objectives"):
		return []
	return [B.integers(raw.objectives) if raw.objectives is Dictionary else raw.objectives]

# The stage's objectives, or its map's (#55), checked against the map with
# every third-party team. A condition's text needs zh and en like other names.
static func objectives_error(stage: Dictionary, index: int) -> String:
	if maps.is_empty():
		return ""
	var fallback: String = maps[index%maps.size()]
	var board := board_for(stage,fallback)
	var ids := Board.ids_error(board.placements,board.parties)
	if not ids.is_empty():
		return "map "+ids
	var value: Variant = stage_objectives(stage)
	if not stage.has("objectives"):
		# The map's value as written: Board.read drops one that is no object.
		var path := Style.Pack.resolve("maps/%s.json" % stage.id)
		if not FileAccess.file_exists(path):
			path = Style.Pack.resolve("maps/%s.json" % fallback)
		var written := map_objectives(path)
		if written.is_empty():
			return ""
		value = written[0]
	var problem := Objectives.error(value,board)
	if problem.is_empty():
		for key: String in Objectives.LISTS:
			for condition: Dictionary in value.get(key,[]):
				if condition.has("text") and not translated(condition.text):
					problem = "objectives.%s text requires zh and en text" % key
	return problem

static func adjustment_error(stage: Dictionary) -> String:
	for key: String in ["player_adjustment","opponent_adjustment"]:
		if stage.has(key):
			var value: Variant = B.integers(stage[key])
			if not value is int or B.adjustment(value)<0:
				return "%s.%s must be an integer from 0 to 39" % [stage.id,key]
	return ""

static func collectible_error(item: Variant) -> String:
	if not item is Dictionary or not B.creatures.has(item.get("creature")):
		return "collectibles requires a unique creature ID"
	if not translated(item.get("name")) or not translated(item.get("description")):
		return "collectibles requires translated name and description"
	if not item.get("image") is String or item.image.ends_with(".json") or Style.Pack.asset("ui",item.image).is_empty():
		return "collectibles image missing"
	return ""

# Every collectible by its ID (its creature): each stage's, its on_defeat's and
# collectibles.json's.
static func catalog() -> Dictionary:
	var found := {}
	for item: Variant in (story_collectibles if story_collectibles is Array else []):
		if item is Dictionary and item.get("creature") is String:
			found[item.creature] = item
	for stage: Variant in stages:
		if not stage is Dictionary:
			continue
		var rules: Variant = stage.get("on_defeat",{})
		for list: Variant in [stage.get("collectibles",[]),rules.get("collectibles",[]) if rules is Dictionary else []]:
			for item: Variant in (list if list is Array else []):
				if item is Dictionary and item.get("creature") is String:
					found.get_or_add(item.creature,item)
	return found

# What a line, option or battle dialogue unlocks (#86): known creatures and
# collectibles, at least one, and whether to show the notice.
static func unlocks_error(value: Variant) -> String:
	if not value is Dictionary:
		return " must be an object"
	for key: Variant in value:
		if key not in UNLOCK_KEYS:
			return " has an unknown key "+str(key)
	if value.has("notice") and not value.notice is bool:
		return ".notice must be true or false"
	var known := catalog()
	var count := 0
	for key: String in ["creatures","collectibles"]:
		var ids: Variant = value.get(key,[])
		if not ids is Array:
			return "."+key+" must be an array"
		for id: Variant in ids:
			if not id is String or ids.count(id)>1 or not (B.creatures if key=="creatures" else known).has(id):
				return ".%s has an unknown or repeated ID %s" % [key,str(id)]
			# A named kind joins no summon list, so a save holding it would not load.
			if key=="creatures" and B.creatures[id].get("named",false):
				return ".creatures has the named creature %s, which can't be summoned" % id
		count += ids.size()
	if count==0:
		return " must name a creature or a collectible"
	return ""

# Whether an unlock shows its notice: its own notice, else the theme's.
static func shows_notice(rules: Dictionary) -> bool:
	var fallback: Variant = Style.Pack.config.get("unlock_notice",false)
	return rules.get("notice",fallback is bool and fallback)

# on_defeat (#54): continue moves the story on after a loss, with its own sets
# and rewards, which are empty unless the stage names them. must_lose plays a
# win the same way. retry and easier choose the offers on the defeat page.
static func on_defeat_error(stage: Dictionary) -> String:
	var rules: Variant = stage.get("on_defeat",{})
	if not rules is Dictionary:
		return " must be an object"
	for key: Variant in rules:
		if key not in DEFEAT_KEYS:
			return " has an unknown key "+str(key)
	for key: String in ["continue","must_lose","retry"]:
		if rules.has(key) and not rules[key] is bool:
			return "."+key+" must be true or false"
	var moves_on: bool = rules.get("continue",false)
	if rules.get("must_lose",false) and not moves_on:
		return ".must_lose needs continue"
	for key: String in ["sets","unlock_creatures","collectibles"]:
		if rules.has(key) and not moves_on:
			return "."+key+" needs continue"
	if rules.has("sets") and not sets_error(rules.sets).is_empty():
		return ".sets"+sets_error(rules.sets)
	if rules.has("unlock_creatures"):
		var error := B.roster_error(rules.unlock_creatures)
		if not error.is_empty():
			return ".unlock_creatures "+error
	if not rules.get("collectibles",[]) is Array:
		return ".collectibles must be an array"
	for item: Variant in rules.get("collectibles",[]):
		var error := collectible_error(item)
		if not error.is_empty():
			return "."+error
	if rules.has("easier"):
		var easier_rules: Variant = B.integers(rules.easier)
		if not easier_rules is Dictionary or easier_rules.is_empty():
			return ".easier must name player_adjustment or opponent_adjustment"
		for key: Variant in easier_rules:
			if key not in ADJUSTMENTS:
				return ".easier has an unknown key "+str(key)
			if not easier_rules[key] is int or B.adjustment(easier_rules[key])<0:
				return ".easier.%s must be an integer from 0 to 39" % key
	return ""

static func defeat_rules(index: int) -> Dictionary:
	return stages[index].get("on_defeat",{})

# Whether a loss here moves the story on.
static func continues(index: int) -> bool:
	return defeat_rules(index).get("continue",false)

# Whether a win here plays as the scripted loss (#54).
static func must_lose(index: int) -> bool:
	return defeat_rules(index).get("must_lose",false)

# What the defeat page offers besides going back: retry and easier, and
# continue on a stage whose loss moves on. Retry is offered by default only
# where the loss does not move on, as before.
static func defeat_offers(index: int) -> Array[String]:
	var rules := defeat_rules(index)
	var offers: Array[String] = []
	if continues(index):
		offers.append("continue")
	if rules.get("retry",not continues(index)):
		offers.append("retry")
	if rules.has("easier"):
		offers.append("easier")
	return offers

# A side's adjustment in this attempt: easier's, when chosen, else the stage's.
func adjustment(stage: Dictionary, key: String) -> int:
	var rules: Dictionary = B.integers(stage.get("on_defeat",{}).get("easier",{}))
	if easier and rules.has(key):
		return rules[key]
	return int(stage.get(key,B.tuning.adjustment))

static func translated(value: Variant) -> bool:
	for lang: String in ["zh","en"]:
		if not value is Dictionary or not value.get(lang) is String or value[lang].strip_edges().is_empty():
			return false
	return true

static func validation_error() -> String:
	if stages.is_empty():
		return "campaign.json must be a nonempty array of stages"
	var story_problem := story_error()
	if not story_problem.is_empty():
		return story_problem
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
		var gate := gate_error(stage)
		if not gate.is_empty():
			return path+"requires"+gate
		var on_win: Variant = stage.get("on_win",{})
		if not on_win is Dictionary or (on_win.has("sets") and not sets_error(on_win.sets).is_empty()):
			return path+"on_win.sets"+(sets_error(on_win.sets) if on_win is Dictionary else " must be in an object")
		var defeat_problem := on_defeat_error(stage)
		if not defeat_problem.is_empty():
			return path+"on_defeat"+defeat_problem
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
		var objectives_problem := objectives_error(stage,i)
		if not objectives_problem.is_empty():
			return path+objectives_problem
		for item: Variant in stage.get("collectibles",[]):
			var item_problem := collectible_error(item)
			if item_problem.is_empty() and items.has(item.creature):
				item_problem = "collectibles requires a unique creature ID"
			if not item_problem.is_empty():
				return path+item_problem
			items[item.creature] = stage.id
		# A loss may give the same item as this stage's win, but no other stage's.
		var lost_items := {}
		for item: Dictionary in stage.get("on_defeat",{}).get("collectibles",[]):
			if lost_items.has(item.creature) or items.get(item.creature,stage.id)!=stage.id:
				return path+"on_defeat.collectibles requires a unique creature ID"
			lost_items[item.creature] = true
		for id: String in lost_items:
			items[id] = stage.id
		var choices := {}
		for ending: Variant in stage.get("endings",[]):
			if i!=stages.size()-1:
				return path+"endings must be on the final stage"
			if not ending is Dictionary or not ending.get("id") is String or ending.id.strip_edges().is_empty() or choices.has(ending.id):
				return path+"endings requires a unique ID"
			choices[ending.id] = true
			if not translated(ending.get("name")) or not ending.get("lines") is Array or ending.lines.is_empty():
				return path+"endings requires a translated name and dialogue lines"
			var ending_gate := gate_error(ending)
			if not ending_gate.is_empty():
				return path+"endings "+ending.id+" requires"+ending_gate
			for entry: Variant in ending.lines:
				if not entry is Dictionary or not translated(entry.get("text")) or (entry.get("speaker") not in ["hero","advisor","narrator"] and not masters.has(entry.get("speaker"))):
					return path+"endings has an invalid speaker or text"
	if story_collectibles!=null:
		if not story_collectibles is Array:
			return "collectibles.json must be an array"
		for item: Variant in story_collectibles:
			var item_problem := collectible_error(item)
			if item_problem.is_empty() and items.has(item.creature):
				item_problem = "collectibles requires a unique creature ID"
			if not item_problem.is_empty():
				return "collectibles.json "+item_problem
			items[item.creature] = ""
	if not Style.Pack.config.get("unlock_notice",false) is bool:
		return "theme.json unlock_notice must be true or false"
	# Story checks run after every stage ID is known, for outcome conditions.
	for stage: Dictionary in stages:
		var problem := stage_story_error(stage)
		if not problem.is_empty():
			return problem
	return ""

static func stage_index(id: String) -> int:
	if id=="":
		return stages.size()
	for i: int in stages.size():
		if stages[i].id==id:
			return i
	return -1

# The first stage that is neither cleared nor skipped and whose requires hold.
# A stage whose requires fail when its turn comes is skipped for good, so the
# story never runs backwards.
static func next_id(state: Dictionary) -> String:
	for stage: Dictionary in stages:
		if stage.id in state.cleared_ids or stage.id in state.get("skipped_ids",[]):
			continue
		if not stage.has("requires") or holds(stage.requires,state):
			return stage.id
		state.get_or_add("skipped_ids",[]).append(stage.id)
	return ""

static func default_name(gender: String, lang: String) -> String:
	var names: Dictionary = defaults.get(gender,masters.master_00.name)
	return names.get(lang,names.en)

func start(gender: String, hero_name: String, job: String) -> void:
	selected = 0
	progress = {"gender":gender,"name":hero_name,"class_id":job,"cleared":0,
		"cleared_ids":[],"next_id":"","unlocked":masters.master_00.creatures.duplicate()}
	progress.next_id = next_id(progress)
	selected = stage_index(progress.next_id)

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

func first_clear(index: int) -> bool:
	return index>=0 and index<stages.size() and stages[index].id==progress.next_id

# A clear's outcome, its stage's on_win.sets (on_defeat.sets for a loss that
# moves on), the pre dialogue's choices, then the sets of its battle dialogue,
# in the order they happened.
static func settle(state: Dictionary, index: int, battle_effects: Array, before: Array = [], lost: bool = false) -> void:
	state.get_or_add("outcomes",{})[stages[index].id] = "lost" if lost else "won"
	apply(state,stages[index].get("on_defeat" if lost else "on_win",{}).get("sets",[]))
	apply(state,before)
	apply(state,battle_effects)

# Called when a stage is won, or lost where the loss moves on, before the lines
# after it. A replay foresees nothing.
func foresee(index: int, battle_effects: Array, lost: bool = false) -> void:
	outlook = {}
	if first_clear(index):
		outlook = progress.duplicate(true)
		settle(outlook,index,battle_effects,chosen_before,lost)

# The creatures and collectibles a first clear gives: on_defeat's for a loss.
static func rewards(index: int, lost: bool) -> Dictionary:
	return defeat_rules(index) if lost else stages[index]

# Only the first clear counts: a replay changes no flags or outcomes.
# battle_effects are the sets of the battle dialogue that played in this battle.
func complete(index: int, battle_effects: Array = [], lost: bool = false) -> Array:
	var added: Array = []
	outlook = {}
	easier = false
	var before := chosen_before.duplicate()
	var after := chosen_after.duplicate()
	forget_choices()
	if not first_clear(index):
		return added
	for id: String in rewards(index,lost).get("unlock_creatures",[]):
		if id not in progress.unlocked:
			progress.unlocked.append(id)
			added.append(id)
	settle(progress,index,battle_effects,before,lost)
	apply(progress,after)
	progress.cleared_ids.append(stages[index].id)
	progress.cleared = progress.cleared_ids.size()
	progress.next_id = next_id(progress)
	selected = stage_index(progress.next_id)
	return added

# Clear rewards first, in stage order, then what the story gave (#86), each once.
# An item the story gave names the stage it came from, even if a later clear
# offers it too.
func collection() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var seen := {}
	var given: Dictionary = progress.get("collected",{})
	for id: String in progress.cleared_ids:
		var index := stage_index(id)
		var stage: Dictionary = stages[index]
		var lost: bool = progress.get("outcomes",{}).get(id)=="lost"
		for item: Dictionary in rewards(index,lost).get("collectibles",[]):
			if not seen.has(item.creature):
				seen[item.creature] = true
				var source := stage_index(str(given.get(item.creature,id)))
				var from: Dictionary = stages[source] if source>=0 and source<stages.size() else stage
				items.append(item.merged({"stage":from.name},true))
	var known := catalog()
	for id: String in given:
		var index := stage_index(given[id])
		if not seen.has(id) and known.has(id) and index>=0 and index<stages.size():
			seen[id] = true
			items.append(known[id].merged({"stage":stages[index].name},true))
	return items

# Whether the player already has a collectible, from a clear or the story.
func owns(id: String) -> bool:
	return collection().any(func(item: Dictionary) -> bool: return item.creature==id)

# Unlocks at once (#86), whatever happens in the battle after; what the player
# already has is skipped, so a retry or a replay gives nothing twice.
# Returns what was new.
func unlock(rules: Dictionary, index: int = selected) -> Dictionary:
	var gained := {"creatures":[],"collectibles":[]}
	if index<0 or index>=stages.size():
		return gained
	var known := catalog()
	for id: Variant in rules.get("creatures",[]):
		if id is String and B.creatures.has(id) and id not in progress.unlocked:
			progress.unlocked.append(id)
			gained.creatures.append(id)
	for id: Variant in rules.get("collectibles",[]):
		if id is String and known.has(id) and not owns(id):
			progress.get_or_add("collected",{})[id] = stages[index].id
			gained.collectibles.append(known[id])
	if not outlook.is_empty():
		outlook.unlocked = progress.unlocked.duplicate()
		if progress.has("collected"):
			outlook.collected = progress.collected.duplicate()
	if not gained.creatures.is_empty() or not gained.collectibles.is_empty():
		unlocked.emit(gained.creatures,gained.collectibles)
	return gained

# The words of an unlock's notice, or "" when it shows none.
func notice(rules: Dictionary, gained: Dictionary, lang: String) -> String:
	if not shows_notice(rules):
		return ""
	var parts: PackedStringArray = []
	var names: PackedStringArray = []
	var records: Dictionary = Style.Pack.records("creatures")
	for id: String in gained.creatures:
		var title: Variant = records.get(id,{}).get("name")
		names.append(title.get(lang,title.get("en",id)) if title is Dictionary else id)
	if not names.is_empty():
		parts.append(Style.terms.unlocked[lang]+" · "+" / ".join(names))
	names.clear()
	for item: Dictionary in gained.collectibles:
		names.append(item.name.get(lang,item.name.get("en","")))
	if not names.is_empty():
		parts.append(Style.terms.album[lang]+" · "+" / ".join(names))
	return "   ".join(parts)

# The notice once an option is picked (#86): the option's gains beside those the
# line's own notice already named, each heading once; "" when the option shows none.
func option_notice(before: Dictionary, rules: Dictionary, gained: Dictionary, lang: String) -> String:
	if not shows_notice(rules):
		return ""
	var both := {"creatures":before.get("creatures",[])+gained.creatures,"collectibles":before.get("collectibles",[])+gained.collectibles}
	return notice({"notice":true},both,lang)

static func endings() -> Array:
	return stages[-1].get("endings",[])

# The endings whose requires hold for this story.
func open_endings() -> Array:
	return endings().filter(allows)

# The sets of the battle dialogue entries that played, applied after a win.
func battle_sets(index: int, fired: Array) -> Array:
	var result: Array = []
	var entries: Variant = dialogue(index).get("battle",[])
	for entry: Variant in (entries if entries is Array else []):
		entry = B.integers(entry)
		if entry is Dictionary and entry.get("id") in fired and entry.get("sets") is Array and sets_error(entry.sets).is_empty():
			result.append_array(entry.sets)
	return result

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

# Lines whose requires fail are left out unless gated is false.
func localized(entries: Array, lang: String, gated: bool = true, choosing: bool = false, from: int = 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i: int in entries.size():
		var entry: Variant = entries[i]
		if not entry is Dictionary or not entry.get("speaker") is String or not entry.get("text") is Dictionary:
			continue
		if gated and not allows(B.integers(entry)):
			continue
		var line: Variant = entry.text.get(lang,entry.text.get("en"))
		if line is String and not line.is_empty():
			var row := {"speaker":entry.speaker,"text":substitute(line)}
			if entry.has("speaker_alias"):
				row.speaker_alias = entry.speaker_alias
			if entry.has("portrait"):
				row.portrait = entry.portrait
			if entry.get("unlocks") is Dictionary:
				row.unlocks = B.integers(entry.unlocks)
			if choosing and entry.has("choices"):
				var shown := options(B.integers(entry),lang)
				if not shown.is_empty():
					row.choices = shown
			row.source = i+from
			result.append(row)
	return result

# A phase's lines from its from-th entry on, with their choices (#81).
func lines(index: int, phase: String, lang: String, from: int = 0) -> Array[Dictionary]:
	var entries: Array = dialogue(index).get(phase,[])
	var result := localized(entries.slice(from),lang,true,true,from)
	if from>0:
		return result
	if result.is_empty():
		var key := "defeat" if phase=="post_defeat" else phase
		result.append({"speaker":"hero","text":substitute(Style.terms[key][lang])})
	return result

func substitute(line: String) -> String:
	return line.replace("{hero}",progress.name)

func player(stage: Dictionary) -> Dictionary:
	var id: String = stage.get("player_master","hero")
	return hero() if id=="hero" else masters[id]

# The board a stage plays on, in its battle and its scenes alike: its own map,
# or the skirmish map at its index when it has none.
func stage_board(index: int) -> Board:
	var board := board_for(stages[index],maps[index%maps.size()])
	# Third-party teams whose requires fail stay home, decided before core sees them.
	if board.parties is Array:
		board.parties = board.parties.filter(func(team: Variant) -> bool: return allows(B.integers(team)))
	# A stage's own objectives replace the map's (#55). Conditions on a team
	# that stayed home are dropped with it.
	if stages[index].has("objectives"):
		var own: Variant = stage_objectives(stages[index])
		board.objectives = own if own is Dictionary else {}
	board.objectives = Objectives.trim(board.objectives,board)
	return board

static func board_for(stage: Dictionary, fallback: String) -> Board:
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
