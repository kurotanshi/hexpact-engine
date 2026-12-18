class_name PactBattle
extends RefCounted

const B = preload("balance.gd")
const Board = preload("battle_map.gd")
const Unit = preload("unit.gd")
const Movement = preload("movement.gd")
const Hex = preload("hex.gd")
const Objectives = preload("objectives.gd")
const ONGOING := -1
const AI_MODES := ["cpu", "hold"]
const NO_CLAIM := -2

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
# Parsed from board.parties. Team i plays side 2 + i and never changes after setup.
var teams: Array[Dictionary] = []

# Skirmishes use the complete roster on both sides and never include third parties.
func setup_skirmish(map: Board, seed_value: int, first: Variant, second: Variant, index: int = B.tuning.adjustment) -> bool:
	if not map.parties.is_empty():
		map = map.clone()
		map.parties = []
		# Conditions on third-party units cannot be met without the teams.
		map.objectives = Objectives.trim(map.objectives, map)
	var players: Array[Dictionary] = []
	var keep_ids := (first is Dictionary and B.added_master(first.get("id"))) or (second is Dictionary and B.added_master(second.get("id")))
	for master: Variant in [first,second]:
		var player := {"id":master.get("class_id") if master is Dictionary else master,"adjustment":index}
		if keep_ids and master is Dictionary and master.has("id"):
			player.master_id = master.id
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
		if player.has("master_id") and not B.valid_master_class(player.master_id,player.id):
			return reject_setup("Player %d invalid master_id" % indices.size())
		indices.append(idx)
	var parsed: Variant = parse_teams(map.parties, map.start_time, map.size)
	if parsed is String:
		return reject_setup(parsed)
	if not map.objectives.is_empty():
		var problem := Objectives.error(map.objectives, map)
		if not problem.is_empty():
			return reject_setup(problem)
	units.clear()
	mp.clear()
	created = [0, 0]
	teams.assign(parsed)
	winner = ONGOING
	board = map.clone()
	rng = seed_value & 0xffffffff
	clock = board.start_time
	fixed_period = {"indoor_dim":0, "indoor_bright":1, "indoor_dark":2}.get(board.lighting, -1)
	for side: int in 2:
		var player: Dictionary = players[side]
		var u: Unit = create(side, player.id, board.starts[side])
		u.master_id = player.get("master_id","")
		u.adjustment = indices[side]
		u.wait = B.tuning.master_wait
		u.skills = player.get("skills", B.default_master_skills()).duplicate()
		u.species = player.get("species", B.recruitable()).duplicate()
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
	# Third-party members may carry an id too, unique beside the placements.
	for team: Dictionary in parsed:
		for member: Dictionary in team.units:
			if member.has("id"):
				if not Board.valid_placed_id(member.id,named):
					return reject_setup("Invalid or duplicate third-party id %s" % str(member.id))
				named[member.id] = true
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
	# Third parties pay nothing and cast for free. Their MP entry stays 0.
	for team: Dictionary in teams:
		mp.append(0)
		created.append(0)
	for i: int in teams.size():
		if teams[i].arrival <= clock and not arrive(i, [], true):
			return reject_setup("Cannot place third party %d" % i)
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

func nearest_free(id: String, origin: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	if origin.x < 0:
		origin = board.starts[0]
	var best := Vector2i(-1, -1)
	var distance := 2147483647
	for y: int in board.size.y:
		for x: int in board.size.x:
			var pos := Vector2i(x, y)
			var d := Hex.distance(origin, pos)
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
		u.skills.append_array(B.creature_skills(row))
		var speed: int = u.stat("speed")
		u.wait = (row.timing + speed - 1) / speed # D-4
	# D-8
	var enemy: Vector2i
	if side >= 2:
		var ally := camp(side)
		var foe := 1 - ally if ally >= 0 else int(Hex.distance(pos, units[1].pos) < Hex.distance(pos, units[0].pos))
		enemy = units[foe].pos
	else:
		enemy = board.starts[1 - side] if units.size() < 2 else units[1 - side].pos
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
	copy.teams = teams
	return copy

# Validates map third_parties. Returns the parsed teams or an error message.
static func parse_teams(parties: Variant, start_time: int, size: Vector2i) -> Variant:
	if not parties is Array:
		return "third_parties must be an array"
	var result: Array[Dictionary] = []
	for i: int in parties.size():
		var entry: Variant = parties[i]
		var name := "Third party %d" % i
		if not entry is Dictionary:
			return name + " must be an object"
		var allied: Variant = entry.get("allied_with")
		if allied != null and not (allied is int and allied in [0, 1]):
			return name + " allied_with must be 0, 1 or null"
		var ai: Variant = entry.get("ai", "cpu")
		if not ai is String or ai not in AI_MODES:
			return name + " ai must be one of %s" % str(AI_MODES)
		var delay: Variant = entry.get("arrive_after", 0)
		if not delay is int or delay < 0:
			return name + " arrive_after must be a non-negative integer"
		var controlled: Variant = entry.get("controlled", false)
		if not controlled is bool:
			return name + " controlled must be a boolean"
		if controlled and allied != 0:
			return name + " controlled needs allied_with 0"
		if not entry.get("captures", controlled) is bool or not entry.get("color", "") is String:
			return name + " captures must be a boolean and color a string"
		if entry.get("color", "") == "side" and allied == null:
			return name + " color side needs allied_with 0 or 1"
		var members: Variant = entry.get("units")
		if not members is Array or members.is_empty():
			return name + " needs at least one unit"
		for member: Variant in members:
			if not member is Dictionary or not B.creatures.has(member.get("creature")):
				return name + " has an unknown creature %s" % str(member)
			if not member.get("x") is int or not member.get("y") is int or not Rect2i(Vector2i.ZERO, size).has_point(Vector2i(member.x, member.y)):
				return name + " has a unit outside the map %s" % str(member)
			var facing: Variant = member.get("facing", 0)
			if not facing is int or facing < 0 or facing >= 6:
				return name + " has an invalid facing %s" % str(member)
			if member.has("as") and not (member.as is String and B.masters.has(member.as)):
				return name + " has an unknown character %s" % str(member)
			if member.has("id") and not (member.id is String and not member.id.strip_edges().is_empty()):
				return name + " has an invalid id %s" % str(member)
		var team := {"allied":-1 if allied == null else allied, "ai":ai, "arrival":start_time + delay,
			"captures":entry.get("captures", controlled), "units":members}
		# Player-controlled teams are a game-layer matter; the key appears only when declared.
		if controlled:
			team.controlled = true
		result.append(team)
	return result

# The master side a side fights for, or -1 for a team hostile to both.
func camp(side: int) -> int:
	return side if side < 2 else teams[side - 2].allied

func allied(a: int, b: int) -> bool:
	return a == b or (camp(a) >= 0 and camp(a) == camp(b))

# The crystal owner after this side ends a turn on a crystal, or NO_CLAIM.
func claimant(side: int) -> int:
	if side < 2:
		return side
	return camp(side) if teams[side - 2].captures else NO_CLAIM

# Third parties cast for free. Masters and their creatures pay from the master's MP.
func price(side: int, effect: Dictionary) -> int:
	return 0 if side >= 2 else effect.mp

func ai_mode(side: int) -> String:
	return "cpu" if side < 2 else teams[side - 2].ai

# Places a third-party team. Later arrivals move to the nearest free tile.
func arrive(index: int, events: Array, strict: bool = false) -> bool:
	var side: int = 2 + index
	for member: Dictionary in teams[index].units:
		var pos := Vector2i(member.x, member.y)
		if at(pos) != null or Movement.cost(board.tile(pos), B.creatures[member.creature], true) < 0:
			if strict:
				return false
			pos = nearest_free(member.creature, pos)
			if pos.x < 0:
				continue
		var u: Unit = create(side, member.creature, pos)
		# Objectives name a member by its id; a member with no free tile never arrives.
		if member.get("id") is String:
			u.member_id = member.id
		if member.has("facing"):
			u.facing = member.facing
		var owner: int = claimant(side)
		if board.crystal(pos) and owner != NO_CLAIM:
			board.owners[pos] = owner
		events.append({"type":"arrive", "unit":u.serial, "side":side})
	return true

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
	# An allied third party acts for its ally. A hostile one counts as P1.
	if acting_side >= 2:
		acting_side = maxi(camp(acting_side), 0)
	if not units[acting_side].alive():
		winner = 1 - acting_side
	elif not units[1 - acting_side].alive():
		winner = acting_side
	else:
		check_objectives(acting_side, events)
		return
	events.append({"type":"end", "winner":winner})

# #55: after the masters, a met win condition makes side 0 the winner and a
# met lose condition side 1. When both are met at once the acting side loses,
# as in D-15; a time step counts as side 0 acting, so its lose condition wins.
func check_objectives(acting_side: int, events: Array) -> void:
	if board.objectives.is_empty() or winner != ONGOING:
		return
	var won := Objectives.first(self, "win")
	var lost := Objectives.first(self, "lose")
	if won < 0 and lost < 0:
		return
	var key := "win" if lost < 0 or (won >= 0 and acting_side == 1) else "lose"
	winner = 0 if key == "win" else 1
	events.append({"type":"end", "winner":winner, "objective":key, "index":won if key == "win" else lost})
