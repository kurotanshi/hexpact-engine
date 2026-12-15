extends RefCounted

const State = preload("battle_state.gd")
const Board = preload("battle_map.gd")
const Unit = preload("unit.gd")
const B = preload("balance.gd")
const STATE_KEYS := ["clock","fixed_period","rng","winner","multiplier"]
const UNIT_KEYS := ["serial","side","id","facing","flags","hp","level","sat","wait","remaining","adjustment","skills","species"]

# Keep the map in the snapshot. A campaign stage may have used a fallback map.
static func encode(s: State) -> Dictionary:
	var b := s.board
	var board := {"lighting":b.lighting,"start_time":b.start_time,"day_cycle_hours":b.day_cycle_hours,
		"terrain":b.terrain,"heights":b.heights,"offset":b.offset,"remaining":b.remaining,
		"placements":b.placements,"starts":[],"owners":[]}
	for p: Vector2i in b.starts:
		board.starts.append([p.x,p.y])
	for p: Vector2i in b.owners:
		board.owners.append([p.x,p.y,b.owners[p]])
	var data := {"board":board,"units":[],"mp":s.mp,"created":s.created}
	for key: String in STATE_KEYS:
		data[key] = s.get(key)
	for u: Unit in s.units:
		var row := {"pos":[u.pos.x,u.pos.y]}
		for key: String in UNIT_KEYS:
			row[key] = u.get(key)
		data.units.append(row)
	return data.duplicate(true)

static func decode(snapshot: Dictionary) -> State:
	var data: Dictionary = B.integers(snapshot.duplicate(true))
	var s := State.new()
	var b := Board.new()
	s.board = b
	var map: Dictionary = data.board
	b.lighting = map.lighting
	b.start_time = map.start_time
	b.day_cycle_hours = map.day_cycle_hours
	b.placements = map.placements
	b.offset = map.offset
	b.remaining = map.remaining
	b.terrain = map.terrain
	b.heights = map.heights
	b.size = Vector2i(b.terrain[0].size(),b.terrain.size())
	for layer: Array in [b.terrain,b.heights]:
		for row: Array in layer:
			row.make_read_only()
		layer.make_read_only()
	for p: Array in map.starts:
		b.starts.append(Vector2i(p[0],p[1]))
	b.starts.make_read_only()
	for p: Array in map.owners:
		b.owners[Vector2i(p[0],p[1])] = p[2]
	for key: String in STATE_KEYS:
		s.set(key,data[key])
	s.mp.assign(data.mp)
	s.created.assign(data.created)
	for row: Dictionary in data.units:
		var u := Unit.new()
		u.pos = Vector2i(row.pos[0],row.pos[1])
		for key: String in UNIT_KEYS:
			u.set(key,row[key])
		s.units.append(u)
	return s
