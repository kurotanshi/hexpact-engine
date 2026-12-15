extends RefCounted

# JSON uses floats. Preserve fractional values so validators can reject invalid indices.
static func integers(value: Variant) -> Variant:
	if value is float and value == int(value):
		return int(value)
	if value is Array or value is Dictionary:
		for key: Variant in (range(value.size()) if value is Array else value.keys()):
			value[key] = integers(value[key])
	return value

static func table(id: String) -> Variant:
	return integers(JSON.parse_string(FileAccess.get_file_as_string("res://data/balance/%s.json" % id)))

static func index(rows: Array, key: String = "id") -> Dictionary:
	var result: Dictionary = {}
	for row: Dictionary in rows:
		result[row[key]] = row
	return result

static func default_masters() -> Dictionary:
	return index(JSON.parse_string(FileAccess.get_file_as_string("res://data/rules/masters.json")))

const MASTER_SLOTS := 6
# Fields a theme's balance/masters.json may set. A new master needs the first
# three; "skirmish": false keeps a master out of the free-battle roster.
const MASTER_FIELDS: Array[String] = ["class_id","creatures","skills","skirmish"]
# Speaker IDs that dialogue and scenes use alongside master IDs.
const SPEAKERS: Array[String] = ["hero","advisor","narrator"]

static var masters: Dictionary = default_masters()
static var tuning: Dictionary = table("tuning")
static var terrain: Array = table("terrain")
static var tiles: Dictionary = {}
static var creatures: Dictionary = index(table("creatures"))
static var classes: Dictionary = index(table("classes"))
static var spells: Dictionary = index(table("spells"))
static var actions: Dictionary = index(spells.values(), "action")
static var basics: Dictionary = index(table("basics"))
static var cycle: Array = table("day_cycle")
static var elements: Array = table("elements")
static var facing: Array = table("facing")
static var sat: Array = table("sat_elements")
static var minutes: Array = table("status_minutes")
static var damage: Array = table("damage_curve")

static func _static_init() -> void:
	for i: int in terrain.size():
		tiles[terrain[i].id] = i

static func valid_content_id(id: Variant) -> bool:
	return id is String and id.is_valid_identifier() and not classes.has(id)

# Validate the complete candidate before publishing any of its tables.
static func load_balance(directory: String) -> String:
	var tables := {}
	for name: String in ["creatures","spells","basics","masters"]:
		var path := directory.path_join(name+".json")
		var rows := default_masters() if name=="masters" else index(table(name))
		tables[name] = rows
		if not FileAccess.file_exists(path):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) != OK:
			return "%s:%d %s" % [path,json.get_error_line(),json.get_error_message()]
		if not json.data is Array:
			return path+" must be an array"
		var seen := {}
		for change: Variant in integers(json.data):
			if not change is Dictionary or not change.has("id"):
				return path+" missing id"
			var id: Variant = change.id
			if name=="basics":
				if not id is int or id<1:
					return path+" invalid basic id"
			elif name=="masters":
				if not id is String:
					return "%s invalid master id %s" % [path,id]
				if not rows.has(id):
					var problem := new_master_error(id,change,tables)
					if not problem.is_empty():
						return "%s %s: %s" % [path,id,problem]
				for field: String in change:
					if field!="id" and field not in MASTER_FIELDS:
						return "%s %s: unsupported field %s" % [path,id,field]
				if change.has("skirmish") and not change.skirmish is bool:
					return "%s %s: skirmish must be true or false" % [path,id]
			elif not valid_content_id(id):
				return "%s invalid id %s" % [path,id]
			if seen.has(id):
				return "%s duplicate id %s" % [path,id]
			seen[id] = true
			var original: Dictionary = rows.get(id,{})
			rows[id] = original.merged(change,true)
	var by_action := {}
	for name: String in ["spells","basics"]:
		for effect: Dictionary in tables[name].values():
			var error := effect_error(effect,name=="basics")
			if not error.is_empty():
				return "%s/%s.json %s: %s" % [directory,name,effect.id,error]
			if name=="spells":
				if by_action.has(effect.action):
					return "%s/spells.json %s: duplicate action %d" % [directory,effect.id,effect.action]
				by_action[effect.action] = effect
	for row: Dictionary in tables.creatures.values():
		var error := creature_error(row,tables)
		if not error.is_empty():
			return "%s/creatures.json %s: %s" % [directory,row.id,error]
	for row: Dictionary in tables.masters.values():
		if not row.class_id is String or not classes.has(row.class_id):
			return "%s/masters.json %s: unknown class_id %s" % [directory,row.id,row.class_id]
		if not valid_master_skills(row.get("skills",[]),tables.spells):
			return "%s/masters.json %s.skills expected 0–%d unique master spells, got %s" % [directory,row.id,MASTER_SLOTS,str(row.skills)]
		var error := roster_error(row.creatures,tables.creatures)
		if not error.is_empty():
			return "%s/masters.json %s.creatures %s" % [directory,row.id,error]
	masters = tables.masters
	creatures = tables.creatures
	spells = tables.spells
	basics = tables.basics
	actions = by_action
	return ""

# A theme may add masters after the built-in ones. The new ID must not name
# anything else the rules or dialogue use, and the row must be complete.
static func new_master_error(id: String, change: Dictionary, tables: Dictionary) -> String:
	if not valid_content_id(id) or id in SPEAKERS or tables.creatures.has(id) or tables.spells.has(id):
		return "new master ID must be an unused identifier"
	for field: String in ["class_id","creatures","skills"]:
		if not change.has(field):
			return "a new master requires class_id, creatures and skills"
	return ""

static func effect_error(e: Dictionary, basic: bool) -> String:
	for key: String in ["kind","variant","mode","range","radius","arc","handler","mp","correction"]:
		if not e.get(key) is int or (key!="correction" and e[key]<0):
			return "invalid "+key
	const MAXIMUM := {"kind":5,"mode":5,"variant":2,"handler":3}
	for field: String in MAXIMUM:
		if e[field]>MAXIMUM[field]:
			return "%s=%d exceeds %d" % [field,e[field],MAXIMUM[field]]
	if basic:
		if e.has("action") or e.kind!=0 or e.variant!=0 or e.mp!=0 or e.radius!=0 or e.mode>=4:
			return "expected a single-target physical basic attack at zero MP"
	elif not e.get("action") is int or (e.action<20 and (e.action<10 or e.action>15)):
		return "invalid action"
	elif not e.get("master",false) is bool or (e.action<20 and not e.get("master",true)):
		return "master must be boolean and cannot disable actions 10–15"
	elif (e.id in default_master_skills()) != (e.action<20):
		return "actions 10–15 are reserved for master spells"
	if e.mode==1 and e.arc not in [16,24,30]:
		return "unsupported arc"
	if e.mode==4 and (e.radius not in [1,2] or e.range!=0):
		return "self-centered attacks need radius 1 or 2 and zero range"
	if e.mode!=4 and e.radius>1:
		return "targeted attacks support radius 0 or 1"
	if (e.kind>=4)!=(e.mode==5):
		return "kind=%d mode=%d: mode 5 requires kind 4 or 5 and vice versa" % [e.kind,e.mode]
	if e.kind!=0 and e.radius>0:
		return "kind=%d requires radius 0, got %d" % [e.kind,e.radius]
	if e.kind==2 and (not e.get("mask") is int or e.mask not in [1,2,4]):
		return "invalid status mask"
	if e.kind==3 and (not e.get("mask",0) is int or e.get("mask",0)!=0):
		return "cleanse cannot set a status mask"
	if not basic and master_spell(e) and e.kind==2:
		for job: Dictionary in classes.values():
			for stats: Dictionary in job.adjustments:
				var duration: int = stats.magic + e.correction
				if duration<0 or duration>=minutes.size():
					return "status correction outside duration table"
	return ""

static func creature_error(row: Dictionary, tables: Dictionary) -> String:
	if row.get("element") not in ["earth","water","fire","sky"]:
		return "invalid element"
	for key: String in ["movement","move","cycle","summon_mp","upkeep","timing","basic"]:
		if not row.get(key) is int or row[key]<0:
			return "invalid "+key
	if row.movement>4 or row.cycle>=cycle.size():
		return "invalid movement or cycle"
	if row.timing<400 or row.timing>1600:
		return "timing must be 400–1600"
	if row.summon_mp==0 or row.upkeep!=((row.summon_mp+7)>>3):
		return "invalid summon_mp or upkeep"
	if not tables.basics.has(row.basic):
		return "unknown basic"
	if not row.has("skill") or (row.skill!=null and not row.skill is String):
		return "invalid skill"
	if not row.get("levels") is Array or row.levels.size()!=3:
		return "expected three levels"
	var skill: Dictionary = tables.spells.get(row.skill,{})
	if row.skill!=null and (skill.is_empty() or master_spell(skill)):
		return "unknown creature skill"
	for level: Variant in row.levels:
		for key: String in ["attack","defense","magic","resistance","speed"]:
			if not level is Dictionary or not level.get(key) is int or level[key]<0:
				return "invalid level "+key
		if level.speed==0:
			return "speed must be positive"
		if skill.get("kind")==2:
			for bonus: int in cycle[row.cycle]:
				var duration: int = level.magic + bonus + skill.correction
				if duration<0 or duration>=minutes.size():
					return "status correction outside duration table"
	return ""

static func roster_error(values: Variant, available: Dictionary = creatures) -> String:
	if not values is Array:
		return "must be an array"
	var seen := {}
	for id: Variant in values:
		if not id is String or not available.has(id):
			return "contains unknown creature %s" % [id]
		if seen.has(id):
			return "contains duplicate creature %s" % [id]
		seen[id] = true
	return ""

static func master_spell(effect: Dictionary) -> bool:
	return effect.action<20 or effect.get("master",false)

static func default_master_skills() -> Array:
	return spells.keys().slice(0,MASTER_SLOTS)

static func valid_master_skills(values: Variant, available: Dictionary = spells) -> bool:
	if not values is Array or values.size()>MASTER_SLOTS:
		return false
	var seen := {}
	for id: Variant in values:
		if not id is String or not available.has(id) or not master_spell(available[id]) or seen.has(id):
			return false
		seen[id] = true
	return true

static func adjustment(value: int, direct: bool = true) -> int:
	if value < 0 or value > (39 if direct else 58):
		return -1
	return value if direct else (17 * maxi(value - 7, 0) + 5) / 22

static func curve(i: int) -> int:
	# D-8
	return damage[clampi(i, tuning.curve_min, tuning.curve_max)]

static func fingerprint() -> String:
	# Roster and spell order affect legal commands and CPU ties.
	return JSON.stringify([tuning,terrain,creatures.values(),classes.values(),spells.values(),
		basics.values(),masters.values(),cycle,elements,facing,sat,minutes,damage],"",true,true).sha256_text()
