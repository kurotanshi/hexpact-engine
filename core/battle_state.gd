class_name PactBattle
extends RefCounted

const B = preload("balance.gd")
const Board = preload("battle_map.gd")
const Unit = preload("unit.gd")
const Movement = preload("movement.gd")
const Hex = preload("hex.gd")
const ONGOING := -1

var board: Board
var units: Array[Unit] = []
var mp: Array[int] = []
var created: Array[int] = [0, 0]
var clock: int
var fixed_period: int = -1
var rng: int
var winner: int = ONGOING
var pending_resolution: bool = false
var multiplier: Variant = B.tuning.event_multiplier # D-8

# Skirmishes use the complete roster on both sides.
func setup_skirmish(map: Board, seed_value: int, first: String, second: String) -> bool:
	return setup(map, seed_value, [{"id":first}, {"id":second}])

# Pass two loadouts in creation order. Optional skills/species restrict availability.
func setup(map: Board, seed_value: int, players: Array, reinforcements: Array = []) -> bool:
	if pending_resolution or players.size() != 2 or map.starts.size() != 2:
		return false
	var indices: Array[int] = []
	for player: Dictionary in players:
		# D-6
		var idx: int = B.adjustment(player.get("adjustment", B.tuning.adjustment), player.get("direct", true))
		if idx < 0 or not B.classes.has(player.get("id")):
			return false
		if not B.roster_error(player.get("species",[])).is_empty() or not B.valid_master_skills(player.get("skills",[])):
			return false
		indices.append(idx)
	units.clear()
	mp.clear()
	created = [0, 0]
	winner = ONGOING
	board = map.clone()
	rng = seed_value & 0xffffffff
	clock = board.start_time
	fixed_period = {"indoor_dim":0, "indoor_bright":1, "indoor_dark":2}.get(board.lighting, -1)
	for side: int in 2:
		var player: Dictionary = players[side]
		var u: Unit = create(side, player.id, board.starts[side])
		u.adjustment = indices[side]
		u.wait = B.tuning.master_wait
		u.skills = player.get("skills", B.spells.keys().slice(0, 6)).duplicate()
		u.species = player.get("species", B.creatures.keys()).duplicate()
		mp.append(u.stat("max_mp") * B.tuning.start_mp_pct / 100) # D-5
		if board.crystal(u.pos):
			board.owners[u.pos] = side
	var placed: Array[String] = []
	for entry: Dictionary in board.placements:
		var pos := Vector2i(entry.x, entry.y)
		var facing: Variant = entry.get("facing", 0)
		if not facing is int or facing < 0 or facing >= 6:
			return false
		if not place(entry.side, entry.creature, pos):
			return false
		if entry.has("facing"):
			units[-1].facing = facing
		if entry.side == 0:
			placed.append(entry.creature)
	# Consume explicit matches once, even when several allies send the same species.
	for group: Dictionary in reinforcements:
		var id: String = group.creature
		if not B.creatures.has(id):
			return false
		for i: int in int(group.count):
			if id in placed:
				placed.erase(id)
			elif not place(0, id, nearest_free(id)):
				return false
	return Board.valid_owners(board.terrain,board.owners)

func place(side: int, id: String, pos: Vector2i) -> bool:
	if side not in [0, 1] or not board.contains(pos) or at(pos):
		return false
	if not B.creatures.has(id) or Movement.cost(board.tile(pos), B.creatures[id], true) < 0:
		return false
	create(side, id, pos)
	if board.crystal(pos):
		board.owners[pos] = side
	return true

func nearest_free(id: String) -> Vector2i:
	var best := Vector2i(-1, -1)
	var distance := 2147483647
	for y: int in board.size.y:
		for x: int in board.size.x:
			var pos := Vector2i(x, y)
			var d := Hex.distance(board.starts[0], pos)
			if d < distance and not at(pos) and Movement.cost(board.tile(pos), B.creatures[id], true) >= 0:
				distance = d
				best = pos
	return best

# Also used for preplaced creatures. Call after setup for those units.
func create(side: int, id: String, pos: Vector2i) -> Unit:
	var u: Unit = Unit.new()
	u.serial = units.size()
	u.id = id
	u.side = side
	u.pos = pos
	u.hp = B.tuning.start_hp # D-5
	if B.creatures.has(id):
		u.flags = Unit.CREATURE
		u.level = B.tuning.start_level
		u.sat = B.tuning.start_sat
		var row: Dictionary = B.creatures[id]
		if row.skill != null:
			u.skills.append(row.skill)
		var speed: int = u.stat("speed")
		u.wait = (row.timing + speed - 1) / speed # D-4
	# D-8
	var enemy: Vector2i = board.starts[1 - side] if units.size() < 2 else units[1 - side].pos
	u.facing = Hex.direction(pos, enemy)
	units.append(u)
	created[side] += 1
	return u

func clone() -> PactBattle:
	var copy: PactBattle = get_script().new()
	copy.board = board.clone()
	for u: Unit in units:
		copy.units.append(u.clone())
	copy.mp = mp.duplicate()
	copy.created = created.duplicate()
	copy.clock = clock
	copy.fixed_period = fixed_period
	copy.rng = rng
	copy.winner = winner
	copy.pending_resolution = pending_resolution
	copy.multiplier = multiplier
	return copy

func roll() -> int:
	# D-11: cloned candidates have independent streams.
	rng = (rng * 0x343fd + 0x269ec3) & 0xffffffff
	return (rng >> 16) & 0x7fff

func at(p: Vector2i) -> Unit:
	for u: Unit in units:
		if u.alive() and u.pos == p:
			return u
	return null

func period() -> int:
	if fixed_period >= 0:
		return fixed_period
	var cycle: int = board.day_cycle_hours * 60
	var hour: int = (clock % cycle) * 24 / cycle
	if hour < 4 or hour >= 20:
		return 2
	return 1 if hour >= 8 and hour < 16 else 0

func check_end(acting_side: int, events: Array) -> void:
	# D-15: the acting side loses if both masters die in the same event.
	if not units[acting_side].alive():
		winner = 1 - acting_side
	elif not units[1 - acting_side].alive():
		winner = acting_side
	else:
		return
	events.append({"type":"end", "winner":winner})
