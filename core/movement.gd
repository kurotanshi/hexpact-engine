extends RefCounted

const B = preload("balance.gd")
const Hex = preload("hex.gd")
const State = preload("battle_state.gd")
const Unit = preload("unit.gd")

# D-1, D-6: an empty profile denotes the master.
static func cost(tile: int, profile: Dictionary, landing: bool) -> int:
	var movement: int = profile.get("movement", B.tuning.master_movement)
	if tile == 16:
		return -1
	if tile in [3, 7, 8, 9]:
		if profile.get("element") == "fire":
			return -1
		if movement == 4:
			return -1 if landing else B.tuning.flyover_cost
	if tile in [10, 11]:
		return B.tuning.flyover_cost if movement == 4 and not landing else -1
	var entry: Variant = B.terrain[tile].costs[movement]
	return -1 if entry == null else entry

# D-2: bounded integer Dijkstra. Keep predecessors even for transit-only tiles.
# The move display can collect reachable D-ZOC stops in the same pass.
static func routes(s: State, u: Unit, zoc_stops: Dictionary = {}) -> Dictionary:
	zoc_stops.clear()
	var profile: Dictionary = B.creatures.get(u.id, {})
	var flying: bool = profile.get("movement", B.tuning.master_movement) == 4
	var occupants: Dictionary = {}
	var zoc: Dictionary = {}
	for other: Unit in s.units:
		if other.alive():
			occupants[other.pos] = true
			if not flying and not s.allied(other.side, u.side):
				for dir: int in 6:
					zoc[Hex.neighbor(other.pos, dir)] = true
	# A shortest route visits each tile at most once, costing at most 3 per tile.
	var budget := mini(u.stat("move"),s.board.size.x*s.board.size.y*3)
	var buckets: Array = []
	for i: int in budget + 1:
		buckets.append([])
	buckets[0].append(u.pos)
	var distance: Dictionary = {u.pos:0}
	var stops: Dictionary = {u.pos:0}
	var previous: Dictionary = {}
	for spent: int in buckets.size():
		for p: Vector2i in buckets[spent]:
			if distance[p] != spent:
				continue
			if p != u.pos and zoc.has(p):
				zoc_stops[p] = true
				continue
			for dir: int in 6:
				var q: Vector2i = Hex.neighbor(p, dir)
				if not s.board.contains(q) or distance.get(q, budget + 1) <= spent + 1:
					continue
				var occupied: bool = occupants.has(q)
				if not flying and (occupied or absi(s.board.elevation(q) - s.board.elevation(p)) > B.tuning.step_height):
					continue
				var tile: int = s.board.tile(q)
				var step: int = cost(tile, profile, false)
				var total: int = spent + step
				if step < 0 or total >= distance.get(q, budget + 1):
					continue
				distance[q] = total
				previous[q] = p
				buckets[total].append(q)
				if not occupied and cost(tile, profile, true) >= 0:
					stops[q] = total
	return {"stops":stops, "previous":previous}
