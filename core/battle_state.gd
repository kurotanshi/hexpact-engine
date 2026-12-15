class_name PactBattle
extends RefCounted

const B = preload("balance.gd")
const Board = preload("battle_map.gd")
const Unit = preload("unit.gd")
const Movement = preload("movement.gd")
const Hex = preload("hex.gd")
const ONGOING := -1

var setup_error := ""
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
func setup_skirmish(map: Board, seed_value: int, first: Variant, second: Variant, index: int = B.tuning.adjustment) -> bool:
	var players: Array[Dictionary] = []
	for master: Variant in [first,second]:
		var player := {"id":master.get("class_id") if master is Dictionary else master,"adjustment":index}
		if master is Dictionary and master.has("skills"):
			player.skills = master.skills
		players.append(player)
	return setup(map,seed_value,players)

func reject_setup(reason: String) -> bool:
	setup_error = reason
	return false

# Pass two loadouts in creation order. Optional skills/species restrict availability.
func setup(map: Board, seed_value: int, players: Array, reinforcements: Array = []) -> bool:
	setup_error = ""
	if pending_resolution or players.size() != 2 or map.starts.size() != 2:
		return reject_setup("Expected two players and two starts, with no pending action")
	if map.starts[0]==map.starts[1] or not map.contains(map.starts[0]) or not map.contains(map.starts[1]):
		return reject_setup("Invalid or overlapping starts %s" % str(map.starts))
	var indices: Array[int] = []
	for player: Variant in players:
		if not player is Dictionary or not player.get("direct",true) is bool:
			return reject_setup("Invalid player %d" % indices.size())
		# D-6
		var value: Variant = player.get("adjustment", B.tuning.adjustment)
		if not value is int:
			return reject_setup("Player %d adjustment must be an integer" % indices.size())
		var idx: int = B.adjustment(value, player.get("direct", true))
		if idx < 0 or not player.get("id") is String or not B.classes.has(player.id):
			return reject_setup("Player %d invalid class or adjustment %s" % [indices.size(),str(player)])
		if not B.roster_error(player.get("species",[])).is_empty() or not B.valid_master_skills(player.get("skills",[])):
			return reject_setup("Player %d invalid species or skills" % indices.size())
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
		u.skills = player.get("skills", B.default_master_skills()).duplicate()
		u.species = player.get("species", B.creatures.keys()).duplicate()
		mp.append(u.stat("max_mp") * B.tuning.start_mp_pct / 100) # D-5
		if board.crystal(u.pos):
			board.owners[u.pos] = side
	var placed: Array[String] = []
	var named := {}
	for entry: Variant in board.placements:
		if not entry is Dictionary or not entry.get("x") is int or not entry.get("y") is int or not entry.get("side") is int or not entry.get("creature") is String:
			return reject_setup("Invalid placement %s" % str(entry))
		if entry.has("id"):
			if not Board.valid_placed_id(entry.id,named):
				return reject_setup("Invalid or duplicate placement id %s" % str(entry.id))
			named[entry.id] = true
		var pos := Vector2i(entry.x, entry.y)
		var facing: Variant = entry.get("facing", 0)
		if not facing is int or facing < 0 or facing >= 6:
			return reject_setup("Invalid facing at %s (expected 0–5)" % pos)
		if not place(entry.side, entry.creature, pos):
			return reject_setup("Cannot place %s at %s for side %d" % [entry.creature,pos,entry.side])
		if entry.has("facing"):
			units[-1].facing = facing
		if entry.side == 0:
			placed.append(entry.creature)
	# Consume explicit matches once, even when several allies send the same species.
	for group: Variant in reinforcements:
		if not group is Dictionary or not group.get("creature") is String or not group.get("count") is int or group.count<1:
			return reject_setup("Invalid reinforcement %s" % str(group))
		var id: String = group.creature
		if not B.creatures.has(id):
			return reject_setup("Unknown reinforcement %s" % id)
		for i: int in int(group.count):
			if id in placed:
				placed.erase(id)
			elif not place(0, id, nearest_free(id)):
				return reject_setup("No free tile for reinforcement %s" % id)
	if not Board.valid_owners(board.terrain,board.owners):
		return reject_setup("Invalid crystal positions or owners")
	return true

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
