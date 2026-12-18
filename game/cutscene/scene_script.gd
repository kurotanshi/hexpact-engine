extends RefCounted

# Reads and checks the staging scripts in scenes. The text of
# every line stays in dialogue; a script only says who moves,
# where the camera looks and which line comes next. tools/scenes.py mirrors
# check() so the scripts can be checked without the editor.

const Board = preload("res://core/battle_map.gd")
const Hex = preload("res://core/hex.gd")
const Movement = preload("res://core/movement.gd")
const B = preload("res://core/balance.gd")

const Pack = preload("../theme_pack.gd")
const StageObject = preload("../battle/stage_object.gd")
const EMOTES: Array[String] = ["exclaim","question","dots","note","sweat","anger","spark"]
const MOTIONS: Array[String] = ["attack","cast","hit"]
const COMMANDS := {
	"fade":[], "camera":[], "enter":["who","at"], "walk":["who","to"], "leave":["who","to"],
	"face":["who","to"], "act":["who","motion"], "emote":["who","icon"],
	"summon":["who","by","at"], "dismiss":["who"], "sparkle":["at"], "shake":[],
	"wait":["time"], "say":["line"], "tide":["level"], "wither":["at"], "filter":["to"],
	"weather":["to"], "place":["id","image","at"], "slide":["id","to"], "remove":["id"], "focus":[],
}
const FILTERS: Array[String] = ["none","gray","sepia"]
const WEATHER: Array[String] = ["none","rain","snow","fog"]
# Depth of field for one shot (#80); the theme's cutscene_focus takes the same values.
const FOCUS_MODES: Array[String] = ["cast","speaker","off"]
# How an indoor map looks in one phase (#84), by the period it shows. The
# battle keeps the period its lighting sets.
const INDOOR := {"indoor_dim":0,"indoor_bright":1,"indoor_dark":2}
const LIGHTS := {"dusk":0,"day":1,"night":2}
const ON_STAGE: Array[String] = ["walk","leave","face","act","emote","dismiss"]
const NONE := Vector2i(-1,-1)

# The fixed period a phase lights the board with: its "light" on an indoor
# map, else the map's own indoor lighting, else -1 (the clock decides).
static func fixed_period(scene: Dictionary, board: Board) -> int:
	if not INDOOR.has(board.lighting):
		return -1
	return LIGHTS.get(scene.get("light"),INDOOR[board.lighting])

static func read(stage_id: String, phase: String) -> Dictionary:
	var data: Variant = Pack.json_at(Pack.resolve("scenes/%s.json" % stage_id))
	if data is Dictionary and data.get(phase) is Dictionary:
		return data[phase]
	return {}

static func cell(value: Variant) -> Vector2i:
	if value is Array and value.size()==2:
		return Vector2i(int(value[0]),int(value[1]))
	return NONE

static func creature(id: String) -> bool:
	return B.creatures.has(id)

static func profile(id: String) -> Dictionary:
	return B.creatures.get(id,{})

static func stands(board: Board, id: String, p: Vector2i) -> bool:
	return board.contains(p) and Movement.cost(board.tile(p),profile(id),true)>=0

static func clock(value: String, fallback: int) -> int:
	if value.contains(":"):
		return value.get_slice(":",0).to_int()*60+value.get_slice(":",1).to_int()
	return fallback

# Breadth-first hex route that ignores other actors. Excludes the start.
static func route(board: Board, id: String, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if a==b:
		return path
	var came: Dictionary[Vector2i,Vector2i] = {a:a}
	var queue: Array[Vector2i] = [a]
	var head := 0
	while head<queue.size():
		var p := queue[head]
		head += 1
		for facing: int in 6:
			var next := Hex.neighbor(p,facing)
			if came.has(next) or not board.contains(next):
				continue
			if Movement.cost(board.tile(next),profile(id),next==b)<0:
				continue
			came[next] = p
			if next==b:
				path.append(next)
				while came[path.back()]!=a:
					path.append(came[path.back()])
				path.reverse()
				return path
			queue.append(next)
	return path

# A floating advisor has no place of its own: it rides beside the hero while the
# hero is on stage. An acting advisor enters, walks and leaves like anyone else.
static func floats(here: Dictionary, who: String) -> bool:
	return who=="advisor" and here.has("hero") and not Pack.advisor_acts()

static func cast_member(who: String, characters: Dictionary) -> bool:
	return who=="hero" or characters.has(who) or who=="advisor" and Pack.advisor_acts()

static func amount(value: Variant, most: float) -> bool:
	return (value is float or value is int) and value>=0 and value<=most

# Readable problems. An empty result means the scene can play.
static func check(scene: Dictionary, lines: Array, board: Board, characters: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	var here: Dictionary = {}
	var cast: Dictionary = scene.get("cast",{})
	for id: String in cast:
		var p := cell(cast[id].get("at"))
		if id=="advisor" and not Pack.advisor_acts() or not stands(board,id,p):
			errors.append("cast %s: bad position" % id)
		here[id] = p
	# Objects by id with their cell count and facing: the map's own first.
	var things: Dictionary = {}
	for entry: Dictionary in StageObject.read(board):
		var size := StageObject.count(entry.get("cells",1))
		var toward := StageObject.facing_to(cell(entry.at),StageObject.cell(entry.get("face")))
		things[entry.id] = {"cells":size,"facing":toward,"middle":StageObject.span(cell(entry.at),size,toward)[size/2]}
	if scene.has("light"):
		if not scene.light is String or not LIGHTS.has(scene.light):
			errors.append("light is dusk, day or night")
		elif not INDOOR.has(board.lighting):
			errors.append("light is only for indoor maps; outdoors the clock sets the light")
	var expected := 0
	var beats: Array = scene.get("beats",[])
	for i: int in beats.size():
		var beat: Dictionary = beats[i]
		var kind: String = beat.get("do","")
		var tag := "#%d %s" % [i,kind]
		if not COMMANDS.has(kind):
			errors.append(tag+": unknown command")
			continue
		var missing := false
		for key: String in COMMANDS[kind]:
			missing = missing or not beat.has(key)
		if missing:
			errors.append(tag+": missing field")
			continue
		var who: String = str(beat.get("who",""))
		if kind in ON_STAGE and not (here.has(who) or kind=="emote" and floats(here,who)):
			errors.append(tag+": %s is not on stage" % who)
			continue
		match kind:
			"say":
				var n := int(beat.line)
				if beat.get("nowait",false):
					errors.append(tag+": a line always waits")
				if n!=expected or n<0 or n>=lines.size():
					errors.append(tag+": expected line %d" % expected)
					continue
				expected = n+1
				if beat.has("emote") and (str(beat.emote) not in EMOTES or not (here.has(lines[n].speaker) or floats(here,str(lines[n].speaker)))):
					errors.append(tag+": bad emote")
			"enter":
				var p := cell(beat.at)
				if here.has(who) or not cast_member(who,characters) or not stands(board,who,p):
					errors.append(tag+": %s cannot enter there" % who)
				here[who] = p
			"summon":
				var p := cell(beat.at)
				if here.has(who) or not creature(who) or not here.has(str(beat.by)) or not stands(board,who,p):
					errors.append(tag+": %s cannot be summoned there" % who)
				here[who] = p
			"walk","leave":
				var goal := cell(beat.to)
				if not stands(board,who,goal) or (goal!=here[who] and route(board,who,here[who],goal).is_empty()):
					errors.append(tag+": %s cannot reach the cell" % who)
				if kind=="leave":
					here.erase(who)
				else:
					here[who] = goal
			"dismiss":
				here.erase(who)
			"act":
				if str(beat.motion) not in MOTIONS:
					errors.append(tag+": unknown motion")
			"emote":
				if str(beat.icon) not in EMOTES:
					errors.append(tag+": unknown emote")
			"tide":
				if int(beat.level) not in [-1,0,1]:
					errors.append(tag+": bad level")
			"wither":
				var p := cell(beat.at)
				if not board.contains(p) or not board.crystal(p):
					errors.append(tag+": not a crystal")
			"filter":
				if str(beat.to) not in FILTERS:
					errors.append(tag+": filter goes to none, gray or sepia")
				if not amount(beat.get("time",0.6),INF):
					errors.append(tag+": time must be a number from 0")
				for key: String in ["strength","vignette"]:
					if not amount(beat.get(key,0.0),1.0):
						errors.append(tag+": %s must be from 0 to 1" % key)
				if not beat.get("dialogue",false) is bool:
					errors.append(tag+": dialogue must be true or false")
			"place":
				var id: Variant = beat.id
				var goal := NONE
				if beat.has("face"):
					goal = cell(beat.face)
					if beat.face is String:
						goal = things[beat.face].middle if things.has(beat.face) else here.get(beat.face,NONE)
				if id is String and (things.has(id) or here.has(id) or cast_member(id,characters) or creature(id) or id in ["hero","advisor","narrator"]):
					errors.append(tag+": %s is already a name on stage" % id)
					continue
				var issue := StageObject.problem(board,beat,goal if board.contains(goal) else NONE)
				if not issue.is_empty():
					errors.append(tag+": "+issue)
					continue
				var from := cell(beat.at)
				var toward := StageObject.facing_to(from,goal)
				var size := StageObject.count(beat.get("cells",1))
				things[id] = {"cells":size,"facing":toward,"middle":StageObject.span(from,size,toward)[size/2]}
			"slide":
				var id := str(beat.id)
				if not things.has(id):
					errors.append(tag+": %s is not placed" % id)
					continue
				var goal := cell(beat.to)
				if not board.contains(goal) or not StageObject.fits(board,goal,things[id].cells,things[id].facing):
					errors.append(tag+": %s does not fit there" % id)
				else:
					things[id].middle = StageObject.span(goal,things[id].cells,things[id].facing)[things[id].cells/2]
				if not amount(beat.get("time",1.0),INF):
					errors.append(tag+": time must be a number from 0")
			"remove":
				if not things.erase(str(beat.id)):
					errors.append(tag+": %s is not placed" % beat.id)
			"focus":
				if not beat.has("mode") and not beat.has("on"):
					errors.append(tag+": focus needs mode or on")
				if beat.has("mode") and (not beat.mode is String or beat.mode not in FOCUS_MODES):
					errors.append(tag+": mode is cast, speaker or off")
				if beat.has("on"):
					if not beat.on is Array or beat.on.is_empty():
						errors.append(tag+": on lists the names to keep sharp")
					else:
						for name: Variant in beat.on:
							if not name is String or not (here.has(name) or things.has(name) or floats(here,name)):
								errors.append(tag+": %s is not on stage" % name)
					if beat.get("mode")=="off":
						errors.append(tag+": on needs depth of field, not mode off")
				if not amount(beat.get("time",0.6),INF):
					errors.append(tag+": time must be a number from 0")
			"weather":
				if not beat.to is String or beat.to not in WEATHER:
					errors.append(tag+": weather goes to none, rain, snow or fog")
				if not amount(beat.get("time",1.0),INF):
					errors.append(tag+": time must be a number from 0")
				if not amount(beat.get("strength",1.0),1.0):
					errors.append(tag+": strength must be from 0 to 1")
	if expected!=lines.size():
		errors.append("uses %d of %d lines" % [expected,lines.size()])
	return errors
