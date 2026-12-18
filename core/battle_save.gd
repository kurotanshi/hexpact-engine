extends RefCounted

const State = preload("battle_state.gd")
const Board = preload("battle_map.gd")
const Unit = preload("unit.gd")
const B = preload("balance.gd")
const Objectives = preload("objectives.gd")
const STATE_KEYS := ["clock","fixed_period","rng","winner","multiplier"]
const UNIT_KEYS := ["serial","side","id","facing","flags","hp","level","sat","wait","remaining","adjustment","skills","species"]

# Keep the map in the snapshot. A campaign stage may have used a fallback map.
static func encode(s: State) -> Dictionary:
	if s.pending_resolution:
		return {}
	var b := s.board
	var board := {"lighting":b.lighting,"start_time":b.start_time,"day_cycle_hours":b.day_cycle_hours,
		"terrain":b.terrain,"heights":b.heights,"offset":b.offset,"remaining":b.remaining,
		"placements":b.placements,"starts":[],"owners":[]}
	if not b.scenery.is_empty():
		board.scenery = b.scenery
	for p: Vector2i in b.starts:
		board.starts.append([p.x,p.y])
	for p: Vector2i in b.owners:
		board.owners.append([p.x,p.y,b.owners[p]])
	# Omit the key without third parties so older snapshots and hashes stay identical.
	if not b.parties.is_empty():
		board.parties = b.parties
	# The same for objectives (#55).
	if not b.objectives.is_empty():
		board.objectives = b.objectives
	var data := {"board":board,"units":[],"mp":s.mp,"created":s.created}
	for key: String in STATE_KEYS:
		data[key] = s.get(key)
	for u: Unit in s.units:
		var row := {"pos":[u.pos.x,u.pos.y]}
		for key: String in UNIT_KEYS:
			row[key] = u.get(key)
		# Legacy snapshots omit identity and keep their original replay hashes.
		if not u.master_id.is_empty():
			row.master_id = u.master_id
		if not u.member_id.is_empty():
			row.member_id = u.member_id
		# #91: only the CPU reads the streak, so replay hashes leave it out.
		if u.streak > 0:
			var aimed: Variant = u.streak_target
			row.streak = [u.streak_spell, [aimed.x,aimed.y] if aimed is Vector2i else aimed, u.streak]
		data.units.append(row)
	return data.duplicate(true)

static func between(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high

static func matches_zero(value: Variant) -> bool:
	return value is int and value == 0

static func pair(value: Variant) -> bool:
	return value is Array and value.size() == 2

static func point(pos: Variant, size: Vector2i, fields: int = 2) -> bool:
	return pos is Array and pos.size() == fields and between(pos[0],0,size.x-1) and between(pos[1],0,size.y-1)

static func valid_streak(streak: Variant, skills: Variant, size: Vector2i) -> bool:
	if not streak is Array or streak.size() != 3 or not streak[0] is String or not streak[0] in skills:
		return false
	var aimed: Variant = streak[1]
	return (aimed == null or (aimed is int and aimed >= 0) or point(aimed,size)) and between(streak[2],1,Unit.STREAK_LIMIT)

static func valid_board(map: Dictionary) -> bool:
	if map.get("lighting") not in ["outdoor","indoor_dim","indoor_bright","indoor_dark"]:
		return false
	if map.has("scenery") and not map.scenery is String:
		return false
	if not between(map.get("start_time"),0,1439) or not between(map.get("day_cycle_hours"),1,0x7fffffff):
		return false
	if not between(map.get("offset"),-B.tuning.water_step,B.tuning.water_step) or not between(map.get("remaining"),0,0x7fffffff):
		return false
	if not map.get("terrain") is Array or map.terrain.is_empty() or not map.terrain[0] is Array or map.terrain[0].is_empty():
		return false
	var size := Vector2i(map.terrain[0].size(),map.terrain.size())
	for key: String in ["heights","terrain"]:
		if not map.get(key) is Array or map[key].size() != size.y:
			return false
		for row: Variant in map[key]:
			if not row is Array or row.size() != size.x:
				return false
			for cell: Variant in row:
				if not between(cell,0,9 if key == "heights" else B.terrain.size()-1):
					return false
	if not pair(map.get("starts")) or not map.get("owners") is Array or not map.get("placements") is Array:
		return false
	if not State.parse_teams(map.get("parties",[]),map.start_time,size) is Array:
		return false
	var occupied := {}
	for start: Variant in map.starts:
		if not point(start,size) or occupied.has(start):
			return false
		occupied[start] = true
	var owners := {}
	for entry: Variant in map.owners:
		if not point(entry,size,3) or not entry[2] is int:
			return false
		var pos := Vector2i(entry[0],entry[1])
		if owners.has(pos):
			return false
		owners[pos] = entry[2]
	if not Board.valid_owners(map.terrain,owners):
		return false
	var named := {}
	for u: Variant in map.placements:
		if not u is Dictionary or not between(u.get("side"),0,1) or not B.creatures.has(u.get("creature")):
			return false
		if u.has("id"):
			if not Board.valid_placed_id(u.id,named):
				return false
			named[u.id] = true
		var pos := [u.get("x"),u.get("y")]
		if not point(pos,size) or occupied.has(pos) or not between(u.get("facing",0),0,5):
			return false
		occupied[pos] = true
	return true

static func valid_unit(row: Dictionary, serial: int, size: Vector2i, sides: int = 2) -> bool:
	if not row.has_all(UNIT_KEYS) or not point(row.get("pos"),size):
		return false
	for key: String in UNIT_KEYS:
		if key not in ["id","skills","species"] and not row[key] is int:
			return false
	if row.serial != serial or not between(row.side,0,sides-1) or not between(row.facing,0,5):
		return false
	if not between(row.hp,0,10) or (row.hp == 0) != bool(row.flags & Unit.DEAD):
		return false
	if row.flags & ~(Unit.CREATURE | Unit.DEAD | 7) or (row.flags & 7) not in [0,1,2,4]:
		return false
	# D-4: even the longest summon delay (timing / speed) fits at speed 1.
	if not between(row.sat,0,100) or not between(row.remaining,0,B.minutes.max()) or not between(row.wait,0,1600):
		return false
	if (row.remaining > 0) != bool(row.flags & 7):
		return false
	if not row.skills is Array or not row.species is Array or not row.id is String:
		return false
	if row.has("master_id") and (serial>=2 or not B.valid_master_class(row.master_id,row.id)):
		return false
	if row.has("member_id") and (serial<2 or not row.member_id is String or row.member_id.is_empty()):
		return false
	if row.has("streak") and not valid_streak(row.streak,row.skills,size):
		return false
	if serial < 2:
		if row.side != serial or row.flags & Unit.CREATURE or not B.classes.has(row.id):
			return false
		if not B.valid_master_skills(row.skills) or not B.roster_error(row.species).is_empty():
			return false
		return row.level == 0 and between(row.adjustment,0,B.classes[row.id].adjustments.size()-1)
	if not (row.flags & Unit.CREATURE) or not B.creatures.has(row.id) or not row.species.is_empty():
		return false
	var creature: Dictionary = B.creatures[row.id]
	return between(row.level,1,creature.levels.size()) and row.skills == B.creature_skills(creature)

static func decode(snapshot: Dictionary) -> State:
	var data: Dictionary = B.integers(snapshot.duplicate(true))
	if not data.has_all(STATE_KEYS) or not data.get("board") is Dictionary or not valid_board(data.board):
		return null
	if not between(data.clock,0,0xffffffff) or not between(data.rng,0,0xffffffff) or not between(data.fixed_period,-1,2):
		return null
	if not between(data.winner,State.ONGOING,1) or (data.multiplier != null and not data.multiplier is int):
		return null
	var map: Dictionary = data.board
	var teams: Array = State.parse_teams(map.get("parties",[]),map.start_time,Vector2i(map.terrain[0].size(),map.terrain.size()))
	var sides: int = 2 + teams.size()
	for key: String in ["mp","created"]:
		if not data.get(key) is Array or data[key].size() != sides:
			return null
	if not data.get("units") is Array or data.units.size() < 2:
		return null
	var s := State.new()
	var b := Board.new()
	s.board = b
	s.teams.assign(teams)
	b.parties = map.get("parties",[])
	b.objectives = map.get("objectives",{}) if map.get("objectives") is Dictionary else {}
	b.lighting = map.lighting
	b.scenery = map.get("scenery","")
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
	if map.has("objectives") and not Objectives.error(map.objectives,b).is_empty():
		return null
	for p: Array in map.owners:
		b.owners[Vector2i(p[0],p[1])] = p[2]
	for key: String in STATE_KEYS:
		s.set(key,data[key])
	var occupied := {}
	s.created.resize(sides)
	s.created.fill(0)
	for row: Variant in data.units:
		if not row is Dictionary or not valid_unit(row,s.units.size(),b.size,sides):
			return null
		var u := Unit.new()
		u.master_id = row.get("master_id","")
		u.member_id = row.get("member_id","")
		if row.has("streak"):
			var aimed: Variant = row.streak[1]
			u.streak_spell = row.streak[0]
			u.streak_target = Vector2i(aimed[0],aimed[1]) if aimed is Array else aimed
			u.streak = row.streak[2]
		u.pos = Vector2i(row.pos[0],row.pos[1])
		for key: String in UNIT_KEYS:
			u.set(key,row[key])
		if u.alive():
			if occupied.has(u.pos):
				return null
			occupied[u.pos] = true
		s.units.append(u)
		s.created[u.side] += 1
	for side: int in 2:
		if not between(data.mp[side],0,s.units[side].stat("max_mp")) or not data.created[side] is int or data.created[side] != s.created[side]:
			return null
		if s.winner == State.ONGOING and not s.units[side].alive():
			return null
		s.mp.append(data.mp[side])
	for i: int in teams.size():
		var side: int = 2 + i
		if not matches_zero(data.mp[side]) or not data.created[side] is int or data.created[side] != s.created[side]:
			return null
		s.mp.append(data.mp[side])
	# Without objectives only a master's death ends a battle.
	if s.winner != State.ONGOING and s.units[1-s.winner].alive() and b.objectives.is_empty():
		return null
	return s
