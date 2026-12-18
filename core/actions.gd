extends RefCounted

const State = preload("battle_state.gd")
const Unit = preload("unit.gd")
const B = preload("balance.gd")
const Hex = preload("hex.gd")
const Movement = preload("movement.gd")
const Timeline = preload("timeline.gd")
const Spells = preload("spells.gd")
const Growth = preload("progression.gd")

# D-17: dismissal leaves the master ready and keeps the creation counter.
static func dismiss(state: State, master_serial: int, creature_serial: int) -> Dictionary:
	var master: Unit = Timeline.ready(state)
	var fail: Dictionary = {"ok":false, "events":[]}
	if master == null or not master.master() or master.serial != master_serial:
		return fail
	if creature_serial < 0 or creature_serial >= state.units.size():
		return fail
	var creature: Unit = state.units[creature_serial]
	if creature.master() or not creature.alive() or creature.side != master.side:
		return fail
	var events: Array = [{"type":"dismiss", "unit":creature_serial, "master":master_serial}]
	creature.change_hp(-creature.hp, events)
	# A dismissed unit may be one an objective names (#55).
	state.check_objectives(master.side, events)
	return {"ok":true, "events":events}

# One command completes one turn. Call Timeline.advance_to_turn separately.
static func move(s: State, actor: int, dest: Vector2i, facing: int = -1) -> Dictionary:
	return apply(s, {"actor":actor, "kind":"move", "dest":dest, "facing":facing})

static func wait(s: State, actor: int, facing: int = -1) -> Dictionary:
	return apply(s, {"actor":actor, "kind":"wait", "facing":facing})

static func attack(s: State, actor: int, target: Vector2i, dest: Variant = null, facing: int = -1) -> Dictionary:
	return apply(s, {"actor":actor, "kind":"attack", "target":target, "dest":dest, "facing":facing})

static func cast(s: State, actor: int, id: String, target: Variant = null, dest: Variant = null, facing: int = -1) -> Dictionary:
	return apply(s, {"actor":actor, "kind":"cast", "id":id, "target":target, "dest":dest, "facing":facing})

static func summon(s: State, actor: int, id: String, target: Vector2i, dest: Variant = null, facing: int = -1) -> Dictionary:
	return apply(s, {"actor":actor, "kind":"summon", "id":id, "target":target, "dest":dest, "facing":facing})

static func configured(u: Unit, id: String) -> bool:
	if not B.spells.has(id) or not u.skills.has(id):
		return false
	return B.master_spell(B.spells[id]) if u.master() else B.creature_skills(B.creatures[u.id]).has(id)

static func can_summon(s: State, u: Unit, id: String, p: Vector2i) -> bool:
	# D-5
	if not u.master() or not u.species.has(id) or not B.creatures.has(id):
		return false
	var row: Dictionary = B.creatures[id]
	return (s.mp[u.side] >= row.summon_mp and s.board.contains(p)
		and Hex.distance(u.pos, p) == 1 and s.at(p) == null
		and absi(s.board.elevation(p) - s.board.elevation(u.pos)) <= B.tuning.summon_height
		and Movement.cost(s.board.tile(p), row, true) >= 0)

static func valid(s: State, u: Unit, kind: String, id: String, target: Variant, moved: bool) -> bool:
	match kind:
		"move", "wait":
			return moved == (kind == "move") and target == null and id.is_empty()
		"summon":
			return target is Vector2i and can_summon(s, u, id, target)
		"attack":
			return id.is_empty() and Spells.legal(s, u, u.basic(), target)
		"cast":
			return configured(u, id) and Spells.legal(s, u, B.spells[id], target)
	return false

static func apply(s: State, cmd: Dictionary) -> Dictionary:
	var result := _commit(s, cmd)
	if result.ok:
		_resolve(s, result.events)
	return result

# Only BattleSession may pause between these steps and expose detached events.
static func _commit(s: State, cmd: Dictionary) -> Dictionary:
	var fail: Dictionary = {"ok":false, "events":[]}
	var u: Unit = Timeline.ready(s)
	if u == null or not cmd.get("actor") is int or cmd.actor != u.serial:
		return fail
	var facing: Variant = cmd.get("facing", -1)
	if not facing is int or facing < -1 or facing >= 6:
		return fail
	if not cmd.get("kind") is String or not cmd.get("id", "") is String:
		return fail
	var kind: String = cmd.kind
	var id: String = cmd.get("id", "")
	var target: Variant = cmd.get("target")
	var dest: Variant = cmd.get("dest")
	if dest == null:
		dest = u.pos
	if not dest is Vector2i or (target != null and not target is Vector2i):
		return fail
	var moved: bool = dest != u.pos
	var path: Array[Vector2i] = []
	var preview: State = s
	if moved:
		var routes: Dictionary = Movement.routes(s, u)
		if not routes.stops.has(dest):
			return fail
		var p: Vector2i = dest
		while p != u.pos:
			path.push_front(p)
			p = routes.previous[p]
		preview = s.clone()
		preview.units[u.serial].pos = dest
	if kind == "cast" and B.spells.has(id) and B.spells[id].mode == 4 and target == null:
		target = dest
	if not valid(preview, preview.units[u.serial], kind, id, target, moved):
		return fail

	var events: Array = []
	if moved:
		events.append({"type":"move", "unit":u.serial, "from":u.pos, "path":path})
		# D-8
		u.facing = Hex.direction(u.pos if path.size() == 1 else path[-2], dest)
		u.pos = dest
	if target != null and target != u.pos:
		u.facing = Hex.direction(u.pos, target)
	if facing != -1:
		u.facing = facing
	events.append({"type":"action", "kind":kind, "unit":u.serial, "id":id, "target":target})
	return {"ok":true, "events":events}

static func _resolve(s: State, events: Array) -> void:
	var action: Dictionary = events.back()
	var u: Unit = s.units[action.unit]
	var kind: String = action.kind
	var id: String = action.id
	var target: Variant = action.target
	var moved: bool = events[0].type == "move"
	var gain: int = 0
	# #91: count the turns in a row this unit casts the same spell.
	var spell: String = id if kind == "cast" else ""
	u.cast_streak = u.cast_streak + 1 if not spell.is_empty() and spell == u.cast_id else int(not spell.is_empty())
	u.cast_id = spell
	u.control_streak = u.control_streak + 1 if not spell.is_empty() and B.spells[spell].kind == 2 else 0
	if kind == "summon":
		s.mp[u.side] -= B.creatures[id].summon_mp
		var summoned: Unit = s.create(u.side, id, target)
		events.append({"type":"summon", "unit":summoned.serial, "wait":summoned.wait})
	elif kind in ["cast", "attack"]:
		var effect: Dictionary = B.spells[id] if kind == "cast" else u.basic()
		s.mp[u.side] -= s.price(u.side, effect)
		gain = Spells.resolve(s, u, effect, target, events)
	Growth.award(u, gain, events)
	# D-2: only the actor's final tile triggers terrain effects.
	if u.alive():
		if s.board.crystal(u.pos):
			var owner: int = s.claimant(u.side)
			if owner != State.NO_CLAIM and s.board.owners.get(u.pos, -1) != owner:
				s.board.owners[u.pos] = owner
				events.append({"type":"capture", "side":owner, "pos":u.pos})
			u.change_hp(B.tuning.crystal_hp, events)
		elif s.board.tile(u.pos) == 5:
			u.change_hp(B.tuning.poison_hp, events)
		elif s.board.tile(u.pos) in [6, 7, 8, 9] and Movement.cost(s.board.tile(u.pos), B.creatures.get(u.id, {}), true) < 0:
			# Also covers a tide expiring under a newly summoned creature.
			u.change_hp(-3, events)
	u.wait = Timeline.delay(kind, moved, u.stat("speed"))
	events.append({"type":"finish", "unit":u.serial, "facing":u.facing, "wait":u.wait, "mp":s.mp[u.side]})
	s.check_end(u.side, events)

# D-11: enumerate each command once with automatic facing. A caller may
# override facing before applying the command to its own clone.
static func legal_actions(s: State, actor: int, costs: Dictionary = {}, include_summons: bool = true, centers: Dictionary = {}) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var active: Unit = Timeline.ready(s)
	if active == null or active.serial != actor:
		return result
	var preview: State = s.clone()
	var u: Unit = preview.units[actor]
	if costs.is_empty():
		costs = Movement.routes(s, active).stops
	var stops: Array = costs.keys()
	stops.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	for p: Vector2i in stops:
		u.pos = p
		result.append({"actor":actor, "dest":p, "kind":"wait" if p == active.pos else "move"})
		add_targets(preview, u, u.basic(), result)
		for id: String in u.skills:
			if configured(u, id):
				add_targets(preview, u, B.spells[id], result, centers)
		if include_summons and u.master():
			for id: String in B.creatures:
				for direction: int in 6:
					var q: Vector2i = Hex.neighbor(p, direction)
					if can_summon(preview, u, id, q):
						result.append({"actor":actor, "dest":p, "kind":"summon", "id":id, "target":q})
	return result

static func add_targets(s: State, u: Unit, effect: Dictionary, result: Array[Dictionary], centers: Dictionary = {}) -> void:
	if s.price(u.side, effect) > s.mp[u.side]:
		return
	var targets: Array = []
	if effect.mode == 5:
		targets.append(null)
	elif effect.mode == 4:
		targets.append(u.pos)
	elif effect.radius > 0 and centers.has(effect.id):
		targets = centers[effect.id]
	elif effect.radius > 0:
		# Arc shots gain up to half the drop. Low tide can reach elevation -1.
		var radius: int = effect.range
		if effect.mode == 1:
			radius += (s.board.elevation(u.pos) + 1) / 2
		for y: int in range(maxi(0, u.pos.y-radius), mini(s.board.size.y, u.pos.y+radius+1)):
			for x: int in range(maxi(0, u.pos.x-radius), mini(s.board.size.x, u.pos.x+radius+1)):
				targets.append(Vector2i(x, y))
	else:
		for victim: Unit in s.units:
			if victim.alive() and s.allied(victim.side, u.side) == (effect.kind in [1,3]):
				targets.append(victim.pos)
	for target: Variant in targets:
		if Spells.legal(s, u, effect, target):
			var spell: bool = effect.has("action")
			result.append({"actor":u.serial, "dest":u.pos, "target":target,
				"kind":"cast" if spell else "attack", "id":effect.id if spell else ""})
