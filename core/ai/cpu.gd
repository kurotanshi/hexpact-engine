extends RefCounted

const Hex = preload("../hex.gd")
const Actions = preload("../actions.gd")
const State = preload("../battle_state.gd")
const Unit = preload("../unit.gd")
const B = preload("../balance.gd")
const Movement = preload("../movement.gd")
const Timeline = preload("../timeline.gd")
const Scoring = preload("scoring.gd")

# Store generation order explicitly because Array.sort_custom is unstable.
static func higher(a: Dictionary, b: Dictionary) -> bool:
	return a.score > b.score or (a.score == b.score and a.order < b.order)

# #91: a CPU unit casts one spell at most this many turns in a row, and a
# spell that puts a status on an enemy (freeze, stone, alloy) at most this many.
const REPEAT_CASTS := 5
const CONTROL_CASTS := 2

# Whether this unit may not cast the spell on its turn.
static func barred(u: Unit, id: String) -> bool:
	return (u.cast_streak >= REPEAT_CASTS and id == u.cast_id) \
		or (u.control_streak >= CONTROL_CASTS and B.spells[id].kind == 2)

# limited: apply the CPU's cast limits (#91). Off when predicting an opponent,
# who may be a player and is not bound by them.
static func generate(state: State, actor: int, extras: Array[Dictionary], limited: bool = true) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var active: Unit = Timeline.ready(state)
	if active == null or active.serial != actor:
		return records
	var costs: Dictionary = Movement.routes(state, active).stops
	if state.ai_mode(active.side) == "hold":
		costs = {active.pos:0}
	var scoring: Scoring = Scoring.new(state.clone(), actor)
	var commands: Array[Dictionary] = Actions.legal_actions(state, actor, costs, false, scoring.area_targets())
	if limited:
		commands = commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind != "cast" or not barred(active, cmd.id))
	var u: Unit = scoring.u
	var original: int = scoring.position(u.pos, 0)
	var species: Dictionary = scoring.species_scores()
	var best: Dictionary
	var base: int
	for cmd: Dictionary in commands:
		if cmd.kind in ["move", "wait"]:
			u.pos = cmd.dest
			base = scoring.position(u.pos, costs[u.pos]) + (scoring.s.roll() & (1 if u.master() else 15))
			best = {"cmd":cmd, "score":base, "order":records.size(), "original":original, "base":base}
			records.append(best)
			continue
		var skill: bool = cmd.kind == "cast"
		var effect: Dictionary = B.spells[cmd.id] if skill else u.basic()
		if effect.mode == 5 and u.master():
			extras.append({"cmd":cmd, "base":base, "original":original})
			continue
		if effect.radius == 0 and cmd.target != null and cmd.target == u.pos:
			continue # D-9
		var value: int = scoring.effect_value(effect, cmd.target)
		if skill:
			value += scoring.penalty(effect.mp, 0)
		if base + value > best.score:
			best.cmd = cmd
			best.score = base + value
	if not species.is_empty():
		# Landing bonuses are independent of species. Only the strongest
		# compatible species on each terrain can win the initial comparison.
		var preferred: Dictionary = {}
		var rank: Dictionary = {}
		for id: String in species:
			rank[id] = rank.size()
		for record: Dictionary in records:
			u.pos = record.cmd.dest
			var priority: int = 0
			for direction: int in 6:
				var q: Vector2i = Hex.neighbor(u.pos, direction)
				if not state.board.contains(q):
					continue
				var tile: int = state.board.tile(q)
				if not preferred.has(tile):
					var top: String = ""
					for id: String in species:
						if (top == "" or species[id] > species[top]) and Movement.cost(tile, B.creatures[id], true) >= 0:
							top = id
					preferred[tile] = top
				var id: String = preferred[tile]
				if id == "" or not Actions.can_summon(scoring.s, u, id, q):
					continue
				var score: int = record.base + species[id] + scoring.landing(q) - scoring.weights.landing_distance * scoring.separation(q)
				var tied: bool = score == record.score and record.cmd.kind == "summon"
				if score > record.score or (tied and (species[id] > priority
						or (species[id] == priority and rank[id] < rank[record.cmd.id]))):
					record.cmd = {"actor":actor, "dest":u.pos, "kind":"summon", "id":id, "target":q}
					record.score = score
					priority = species[id]
					record.species_score = priority
	state.rng = scoring.s.rng
	records.sort_custom(higher)
	for record: Dictionary in records:
		record.cmd.facing = scoring.facing(record.cmd)
	return records

static func discount(value: int, elapsed: int) -> int:
	return (value * (192 - elapsed * 192 / B.tuning.ai.window)) >> 8

static func simulate(state: State, first: Dictionary) -> int:
	var s: State = state.clone()
	var actor: Unit = s.units[first.cmd.actor]
	var side: int = actor.side
	var ai: Dictionary = B.tuning.ai
	var limit: int = mini(ai.window, maxi(ai.master_window if actor.master() else 0,
		Timeline.delay("attack", true, actor.stat("speed"))))
	var elapsed: int = 0
	var total: int = 0
	var step: Dictionary = first
	for depth: int in ai.reply_depth + 1:
		var gain: int = step.score - step.original
		var result: Dictionary = Actions.apply(s, step.cmd)
		assert(result.ok)
		total += discount(gain if s.allied(actor.side, side) else -gain, elapsed)
		if s.winner != State.ONGOING or elapsed >= limit:
			break
		var next: Unit = Timeline.next(s)
		var dt: int = mini(next.wait + next.remaining, limit - elapsed)
		var events: Array = []
		var before := s.clock
		Timeline.advance(s, dt, events, true)
		elapsed += s.clock - before
		for event: Dictionary in events:
			if event.type == "arrears":
				var lost: Unit = s.units[event.unit]
				var loss: int = discount(ai.timing * B.creatures[lost.id].timing, elapsed)
				total += -loss if s.allied(lost.side, side) else loss
		actor = Timeline.ready(s)
		if actor == null or depth == ai.reply_depth:
			break
		step = generate(s, actor.serial, [], s.allied(actor.side, side))[0]
	return total

# The caller supplies the serial returned by Timeline.advance_to_turn.
static func choose(state: State, actor_serial: int) -> Dictionary:
	var extras: Array[Dictionary] = []
	var records: Array[Dictionary] = generate(state, actor_serial, extras)
	if records.is_empty():
		return {"actor":actor_serial, "kind":"wait"}
	var u: Unit = state.units[actor_serial]
	var ai: Dictionary = B.tuning.ai
	var cap: int = ai.master_candidates if u.master() else ai.creature_candidates
	if records[0].score >= 0x1f20c:
		cap = 1
	var chosen: Dictionary = records[0]
	var high: int = simulate(state, records[0])
	for i: int in range(1, mini(cap, records.size())):
		var score: int = simulate(state, records[i])
		if score > high:
			high = score
			chosen = records[i]
	var best: Dictionary = chosen.cmd
	if not u.master():
		return best
	var scoring: Scoring = Scoring.new(state.clone(), actor_serial)
	scoring.u.pos = best.dest
	var selected: Dictionary = best
	# Retry the selected species before global spells, always at the same endpoint.
	if selected.kind == "summon":
		for direction: int in 6:
			var q: Vector2i = Hex.neighbor(selected.dest, direction)
			if q == selected.target or not Actions.can_summon(scoring.s, scoring.u, selected.id, q):
				continue
			var cmd: Dictionary = selected.duplicate()
			cmd.target = q
			var value: int = chosen.base + chosen.species_score + scoring.landing(q) - scoring.weights.landing_distance * scoring.separation(q)
			var score: int = simulate(state, {"cmd":cmd, "original":chosen.original, "score":value})
			if score > high:
				best = cmd
				high = score
	for candidate: Dictionary in extras:
		var cmd: Dictionary = candidate.cmd
		if cmd.dest != selected.dest:
			continue
		var effect: Dictionary = B.spells[cmd.id]
		candidate.score = candidate.base + scoring.effect_value(effect, null) + scoring.penalty(effect.mp, 0)
		cmd.facing = scoring.facing(cmd)
		var score: int = simulate(state, candidate)
		if score > high:
			best = cmd
			high = score
	return best
