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

static func roster_error(values: Variant) -> String:
	if not values is Array:
		return "must be an array"
	var seen := {}
	for id: Variant in values:
		if not id is String or not creatures.has(id):
			return "contains unknown creature %s" % [id]
		if seen.has(id):
			return "contains duplicate creature %s" % [id]
		seen[id] = true
	return ""

static func valid_master_skills(values: Variant) -> bool:
	if not values is Array:
		return false
	var seen := {}
	for id: Variant in values:
		if not id is String or not spells.has(id) or spells[id].action >= 20 or seen.has(id):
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
