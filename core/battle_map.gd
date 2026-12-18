class_name PactMap
extends RefCounted

const CRYSTALS := [12,13,14,15]
const B = preload("balance.gd")

var lighting: String = "outdoor"
# Name of the theme's scenery set for this battle. Display only.
var scenery: String = ""
# Weather over this map's battle and cutscenes (#71). Display only.
var weather: Variant = null
# Objects such as vehicles or gates that stand on the map (#73). Display only.
var objects: Array = []
# Hand-placed decorations on tile tops (#72). Display only.
var decor: Array = []
var start_time: int = B.tuning.start_clock
var day_cycle_hours: int = 24
var size: Vector2i
var terrain: Array = []
var heights: Array
var starts: Array[Vector2i] = []
var placements: Array = []
# Optional third-party teams. Each team gets side 2, 3, … in declaration order.
var parties: Array = []
# Optional win and lose conditions (#55). Empty keeps the master-only rule.
var objectives: Dictionary = {}
var owners: Dictionary[Vector2i, int] = {}
var offset: int = 0
var remaining: int = 0

func read(path: String) -> void:
	var data: Dictionary = B.integers(JSON.parse_string(FileAccess.get_file_as_string(path)))
	terrain = []
	starts = []
	owners = {}
	offset = 0
	remaining = 0
	placements = data.get("units", [])
	parties = data.get("third_parties", [])
	objectives = data.objectives if data.get("objectives") is Dictionary else {}
	lighting = data.get("lighting", "outdoor")
	scenery = data.scenery if data.get("scenery") is String else ""
	weather = data.get("weather")
	objects = data.objects if data.get("objects") is Array else []
	decor = data.decor if data.get("decor") is Array else []
	day_cycle_hours = data.get("day_cycle_hours", 24)
	start_time = B.tuning.start_clock
	if data.has("start_time"):
		var parts: PackedStringArray = data.start_time.split(":")
		start_time = parts[0].to_int() * 60 + parts[1].to_int()
	size = Vector2i(data.width, data.height)
	heights = data.heights
	for row: Array in heights:
		row.make_read_only()
	heights.make_read_only()
	for row: Array in data.terrain:
		var ids: Array[int] = []
		for id: String in row:
			ids.append(B.tiles[id])
		ids.make_read_only()
		terrain.append(ids)
	terrain.make_read_only()
	for entry: Array in data.crystals:
		owners[Vector2i(entry[0], entry[1])] = entry[2]
	for p: Array in data.starts:
		starts.append(Vector2i(p[0], p[1]))
	starts.make_read_only()

func clone() -> PactMap:
	var copy: PactMap = get_script().new()
	# Immutable map layers are shared between simulations.
	copy.lighting = lighting
	copy.scenery = scenery
	copy.weather = weather
	copy.objects = objects
	copy.decor = decor
	copy.start_time = start_time
	copy.day_cycle_hours = day_cycle_hours
	copy.size = size
	copy.terrain = terrain
	copy.heights = heights
	copy.starts = starts
	copy.placements = placements
	copy.parties = parties
	copy.objectives = objectives
	copy.owners = owners.duplicate()
	copy.offset = offset
	copy.remaining = remaining
	return copy

# A placement may carry an "id" so dialogue and cameras can name that unit.
# Placements become units right after the two masters, in order.
func placed_serial(id: Variant) -> int:
	for i: int in placements.size():
		var entry: Variant = placements[i]
		if entry is Dictionary and entry.has("id") and entry.id==id:
			return 2+i
	return -1

func placed_ids() -> Array:
	var ids := []
	for entry: Variant in placements:
		if entry is Dictionary and entry.get("id") is String:
			ids.append(entry.id)
	return ids

# Names a placement may not take, because speakers and masters already use them.
# "" when every placement and third-party member id is valid and unique, as setup requires.
static func ids_error(placements: Variant, parties: Variant) -> String:
	var entries: Array = placements.duplicate() if placements is Array else []
	for team: Variant in parties if parties is Array else []:
		if team is Dictionary and team.get("units") is Array:
			entries.append_array(team.units)
	var taken := {}
	for entry: Variant in entries:
		if entry is Dictionary and entry.has("id"):
			if not valid_placed_id(entry.id, taken):
				return "has an invalid or duplicate unit id %s" % str(entry.id)
			taken[entry.id] = true
	return ""

static func valid_placed_id(id: Variant, taken: Dictionary) -> bool:
	return id is String and not id.strip_edges().is_empty() and not taken.has(id) and id not in ["hero","advisor","narrator"] and not B.masters.has(id)

func contains(p: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, size).has_point(p)

func tile(p: Vector2i) -> int:
	# D-3
	var base: int = terrain[p.y][p.x]
	return clampi(base + offset, 6, 9) if base >= 6 and base <= 9 else base

func elevation(p: Vector2i) -> int:
	return heights[p.y][p.x] + tile(p) - terrain[p.y][p.x]

func crystal(p: Vector2i) -> bool:
	return tile(p) in CRYSTALS

static func valid_owners(tiles: Array, records: Dictionary) -> bool:
	var count := 0
	for y: int in tiles.size():
		for x: int in tiles[y].size():
			if tiles[y][x] in CRYSTALS:
				if records.get(Vector2i(x,y)) not in [-1,0,1]:
					return false
				count += 1
	return count == records.size()

func tide(sign_value: int) -> void:
	# D-3: only matching casts extend the current duration.
	var next: int = sign_value * B.tuning.water_step
	remaining = (remaining if next == offset else 0) + B.tuning.water_minutes
	offset = next
