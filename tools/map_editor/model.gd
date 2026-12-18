extends RefCounted

const Objectives = preload("res://core/objectives.gd")
const B = preload("res://core/balance.gd")
const Board = preload("res://core/battle_map.gd")
const Hex = preload("res://core/hex.gd")
const PLAIN := "terrain_plain"
const LIGHTS := ["outdoor", "indoor_bright", "indoor_dim", "indoor_dark"]
enum Tool { PAINT, FILL, RAISE, LOWER, LEVEL, CRYSTAL, START, UNIT, ERASE }

# Keep the source dictionary, including optional campaign fields and key order.
var data: Dictionary
var path := ""
var saved: Dictionary
var past: Array[Dictionary]
var future: Array[Dictionary]
var before: Dictionary
var touched: Dictionary

func _init() -> void:
	data = {"name_zh":"新地圖", "name_en":"New map", "lighting":"outdoor",
		"start_time":"08:00", "day_cycle_hours":24, "width":0, "height":0,
		"terrain":[], "heights":[], "crystals":[], "starts":[[1,4],[11,4]]}
	resize_map(Vector2i(13,9))
	paint(Vector2i(6,4), "terrain_crystal1")
	reset(data, "")

func reset(source: Dictionary, file: String) -> void:
	data = source
	path = file
	saved = data.duplicate(true)
	past.clear()
	future.clear()
	before = {}
	touched.clear()

func dirty() -> bool:
	return saved != data

static func coordinates(entry: Variant, count: int) -> bool:
	if not entry is Array or entry.size() != count:
		return false
	for n: Variant in entry:
		if not n is int:
			return false
	return true

# Reject broken structures before replacing the open document. Logical errors
# (including bad starts, heights or placements) remain editable.
static func readable(d: Dictionary) -> bool:
	for key: String in ["width", "height"]:
		if not d.get(key) is int or d[key] < 1 or d[key] > 32:
			return false
	for key: String in ["name_zh","name_en","lighting","start_time"]:
		if not d.get(key) is String:
			return false
	if not d.get("day_cycle_hours") is int:
		return false
	for key: String in ["heights","terrain"]:
		if not d.get(key) is Array or d[key].size() != d.height:
			return false
		for row: Variant in d[key]:
			if not row is Array or row.size() != d.width:
				return false
			for value: Variant in row:
				if (key == "heights" and not value is int) or (key == "terrain" and not B.tiles.has(value)):
					return false
	if not d.get("starts") is Array or d.starts.size() != 2 or not d.get("crystals") is Array:
		return false
	for start: Variant in d.starts:
		if not coordinates(start, 2):
			return false
	for gem: Variant in d.crystals:
		if not coordinates(gem, 3):
			return false
	if not d.get("units", []) is Array:
		return false
	for u: Variant in d.get("units", []):
		if not u is Dictionary or not u.get("creature") is String:
			return false
		for key: String in ["side","x","y","facing"]:
			if not u.get(key, 0 if key == "facing" else null) is int:
				return false
	return true

func open(file: String) -> Error:
	var input := FileAccess.open(file, FileAccess.READ)
	if not input:
		return FileAccess.get_open_error()
	var json := JSON.new()
	if json.parse(input.get_as_text()) != OK or not json.data is Dictionary:
		return ERR_PARSE_ERROR
	var source: Dictionary = B.integers(json.data)
	if not readable(source):
		return ERR_INVALID_DATA
	reset(source, file)
	return OK

func save(file: String) -> Error:
	# Write beside the target so a failed write never truncates the original.
	var tmp := file + ".%d.tmp" % OS.get_process_id()
	var output := FileAccess.open(tmp, FileAccess.WRITE)
	if not output:
		return FileAccess.get_open_error()
	var written := output.store_string(JSON.stringify(data, "  ", false) + "\n")
	output.flush()
	var result := output.get_error() if written else ERR_FILE_CANT_WRITE
	output.close()
	if result == OK:
		result = DirAccess.rename_absolute(tmp, file)
	if result != OK:
		DirAccess.remove_absolute(tmp)
		return result
	path = file
	saved = data.duplicate(true)
	return OK

func size() -> Vector2i:
	return Vector2i(data.width, data.height)

static func point(entry: Array) -> Vector2i:
	return Vector2i(entry[0], entry[1])

func contains(p: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, size()).has_point(p)

func begin() -> void:
	before = data.duplicate(true)
	touched.clear()

func finish() -> void:
	if not before.is_empty() and before != data:
		past.append(before)
		future.clear()
	before = {}
	touched.clear()

func undo() -> void:
	finish()
	if not past.is_empty():
		future.append(data)
		data = past.pop_back()

func redo() -> void:
	finish()
	if not future.is_empty():
		past.append(data)
		data = future.pop_back()

func properties(values: Dictionary) -> void:
	begin()
	var dim := Vector2i(values.get("width", data.width), values.get("height", data.height))
	if dim != size():
		resize_map(dim)
	for key: String in ["name_zh","name_en","lighting","start_time","day_cycle_hours"]:
		if values.has(key):
			data[key] = values[key]
	finish()

func resize_map(dim: Vector2i) -> void:
	data.width = clampi(dim.x, 1, 32)
	data.height = clampi(dim.y, 1, 32)
	for key: String in ["terrain","heights"]:
		var rows: Array = data[key]
		rows.resize(data.height)
		for y: int in data.height:
			if rows[y] == null:
				rows[y] = []
			var row: Array = rows[y]
			if row.size() > data.width:
				row.resize(data.width)
			while row.size() < data.width:
				row.append(PLAIN if key == "terrain" else 0)
	data.crystals = data.crystals.filter(func(g: Array) -> bool: return contains(point(g)))
	if data.has("units"):
		data.units = data.units.filter(func(u: Dictionary) -> bool: return contains(Vector2i(u.x,u.y)))
	for party: Variant in data.get("third_parties",[]):
		if party is Dictionary and party.get("units") is Array:
			party.units = party.units.filter(func(u: Variant) -> bool: return u is Dictionary and contains(Vector2i(u.get("x",-1),u.get("y",-1))))
	for start: Array in data.starts:
		var p := point(start).clamp(Vector2i.ZERO, size()-Vector2i.ONE)
		start[0] = p.x
		start[1] = p.y

# Vector2i orders by column, then row. The centre cell belongs to neither half.
func mirror() -> bool:
	var end := size() - Vector2i.ONE
	var start := point(data.starts[0])
	var other := end - start
	if not contains(start) or start == other:
		return false
	var left := start < other
	begin()
	data.starts[1] = [other.x,other.y]
	for y: int in data.height:
		for x: int in data.width:
			var p := Vector2i(x,y)
			var q := end - p
			if (p < q) == left:
				data.terrain[q.y][q.x] = data.terrain[y][x]
				data.heights[q.y][q.x] = data.heights[y][x]
	data.crystals = []
	for g: Array in before.crystals:
		var p := point(g)
		var q := end - p
		if p == q:
			data.crystals.append(g.duplicate())
		elif (p < q) == left:
			data.crystals.append(g.duplicate())
			data.crystals.append([q.x,q.y,1-g[2] if g[2] in [0,1] else g[2]])
	if data.has("units"):
		data.units = []
		for u: Dictionary in before.units:
			var p := Vector2i(u.x,u.y)
			var q := end - p
			if p == q:
				data.units.append(u.duplicate(true))
			elif (p < q) == left:
				data.units.append(u.duplicate(true))
				var copy := u.duplicate(true)
				copy.x = q.x
				copy.y = q.y
				copy.side = 1-u.side
				if copy.has("facing") and copy.facing >= 0 and copy.facing < 6:
					copy.facing = (copy.facing+3) % 6
				data.units.append(copy)
	finish()
	return true

func unit_at(p: Vector2i) -> Dictionary:
	for u: Dictionary in data.get("units", []):
		if Vector2i(u.x,u.y) == p:
			return u
	return {}

func paint(p: Vector2i, tile: String) -> void:
	data.terrain[p.y][p.x] = tile
	var crystal := tile.begins_with("terrain_crystal")
	var found := false
	for i: int in range(data.crystals.size()-1,-1,-1):
		var g: Array = data.crystals[i]
		if point(g) == p:
			if not crystal or found:
				data.crystals.remove_at(i)
			else:
				g[2] = clampi(g[2],-1,1)
				found = true
	if crystal and not found:
		data.crystals.append([p.x,p.y,-1])

func fill(p: Vector2i, tile: String) -> void:
	var old: String = data.terrain[p.y][p.x]
	if old == tile:
		return
	var pending := [p]
	while not pending.is_empty():
		var cell: Vector2i = pending.pop_back()
		paint(cell, tile)
		for dir: int in 6:
			var q := Hex.neighbor(cell,dir)
			if contains(q) and data.terrain[q.y][q.x] == old and not touched.has(q):
				touched[q] = true
				pending.append(q)

func stamp(tool: Tool, center: Vector2i, value: Variant = null, brush: int = 1) -> void:
	var single := before.is_empty()
	if single:
		begin()
	var radius := brush - 1 if tool in [Tool.PAINT,Tool.RAISE,Tool.LOWER,Tool.LEVEL,Tool.CRYSTAL,Tool.ERASE] else 0
	for y: int in range(center.y-radius,center.y+radius+1):
		for x: int in range(center.x-radius,center.x+radius+1):
			var p := Vector2i(x,y)
			if contains(p) and not touched.has(p) and Hex.distance(center,p) <= radius:
				touched[p] = true
				apply(tool,p,value)
	if single:
		finish()

func apply(tool: Tool, p: Vector2i, value: Variant) -> void:
	var row: Array = data.heights[p.y]
	match tool:
		Tool.PAINT: paint(p,value)
		Tool.FILL: fill(p,value)
		Tool.RAISE: row[p.x] = mini(row[p.x]+1,9)
		Tool.LOWER: row[p.x] = maxi(row[p.x]-1,0)
		Tool.LEVEL: row[p.x] = clampi(value,0,9)
		Tool.CRYSTAL:
			var tile: String = data.terrain[p.y][p.x]
			paint(p, PLAIN if tile.begins_with("terrain_crystal") else "terrain_crystal1")
		Tool.START: data.starts[value] = [p.x,p.y]
		Tool.UNIT:
			var u := unit_at(p)
			if u.is_empty():
				if not data.has("units"):
					data.units = []
				u = {"side":value.side,"creature":value.creature,"x":p.x,"y":p.y}
				data.units.append(u)
			u.merge(value,true)
		Tool.ERASE:
			var u := unit_at(p)
			if not u.is_empty():
				data.units.erase(u)

# Mutable preview, isolated from PactMap.read's frozen runtime layers.
func board() -> Board:
	var b := Board.new()
	b.size = size()
	b.lighting = data.lighting
	b.scenery = data.scenery if data.get("scenery") is String else ""
	b.start_time = data.start_time.get_slice(":",0).to_int()*60 + data.start_time.get_slice(":",1).to_int()
	b.day_cycle_hours = maxi(1,data.day_cycle_hours)
	b.heights = data.heights.duplicate(true)
	for row: Array in data.terrain:
		b.terrain.append(row.map(func(tile: String) -> int: return B.tiles[tile]))
	b.parties = B.integers(data.get("third_parties",[]).duplicate(true))
	b.objectives = B.integers(data.objectives.duplicate(true)) if data.get("objectives") is Dictionary else {}
	for g: Array in data.crystals:
		b.owners[point(g)] = clampi(g[2],-1,1)
	for start: Array in data.starts:
		b.starts.append(point(start))
	b.placements = data.get("units",[]).duplicate(true)
	return b
