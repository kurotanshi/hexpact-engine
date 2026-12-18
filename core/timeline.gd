extends RefCounted

const B = preload("balance.gd")
const State = preload("battle_state.gd")
const Unit = preload("unit.gd")
const Objectives = preload("objectives.gd")

static func delay(kind: String, moved: bool, speed: int) -> int:
	# D-4
	var base: int = B.tuning.minutes[kind]
	if moved and kind in ["attack", "cast", "summon"]:
		base += B.tuning.move_extra
	return (base * B.tuning.speed_scale + speed - 1) / speed

static func earlier(a: Unit, b: Unit) -> bool:
	return a.wait + a.remaining < b.wait + b.remaining

static func upcoming(s: State) -> Array[Unit]:
	var order: Array[Unit] = []
	if s.winner == State.ONGOING:
		for u: Unit in s.units:
			if u.alive():
				# Insert after ties to preserve creation order.
				order.insert(order.bsearch_custom(u, earlier, false), u)
	return order

static func next(s: State) -> Unit:
	if s.winner != State.ONGOING:
		return null
	var best: Unit = null
	for u: Unit in s.units:
		if u.alive() and (best == null or earlier(u, best)):
			best = u
	return best

static func ready(s: State) -> Unit:
	if s.pending_resolution:
		return null
	var u: Unit = next(s)
	return u if u != null and u.wait + u.remaining == 0 else null

static func advance_to_turn(s: State, events: Array) -> Unit:
	var u: Unit = next(s)
	while u != null and u.wait + u.remaining > 0:
		advance(s, u.wait + u.remaining, events, true)
		u = next(s)
	return u

static func economy(s: State, side: int) -> Dictionary:
	if side >= 2:
		return {"income":0, "upkeep":0, "living":[]}
	var income: int = s.units[side].stat("magic") * (2 + s.board.owners.values().count(side))
	var upkeep: int = 0
	var living: Array[Unit] = []
	for u: Unit in s.units:
		if u.side == side and u.alive() and not u.master():
			living.append(u)
			upkeep += u.upkeep()
	return {"income":income, "upkeep":upkeep, "living":living}

static func settle(s: State, side: int, events: Array) -> void:
	var master: Unit = s.units[side]
	var flow: Dictionary = economy(s, side)
	var amount: int = s.mp[side] + flow.income - flow.upkeep
	for u: Unit in flow.living:
		if amount >= 0:
			break
		amount += u.upkeep()
		events.append({"type":"arrears", "unit":u.serial})
		u.change_hp(-10, events)
	s.mp[side] = mini(amount, master.stat("max_mp"))
	events.append({"type":"hour", "side":side, "mp":s.mp[side]})

# D-4: split at each boundary so that event order also survives a long jump.
static func advance(s: State, minutes: int, events: Array, stop_at_turn: bool = false) -> void:
	while minutes > 0 and s.winner == State.ONGOING:
		var step: int = mini(minutes, 60 - s.clock % 60)
		if s.fixed_period < 0:
			# Each period boundary is a multiple of one sixth of the cycle.
			var sixth: int = s.board.day_cycle_hours * 10
			step = mini(step, sixth - s.clock % sixth)
		if s.board.remaining > 0:
			step = mini(step, s.board.remaining)
		for u: Unit in s.units:
			if u.alive() and u.remaining > 0:
				step = mini(step, u.remaining)
		for team: Dictionary in s.teams:
			if team.arrival > s.clock:
				step = mini(step, team.arrival - s.clock)
		# #55: stop on the minute a time condition comes due.
		if not s.board.objectives.is_empty():
			var due: int = Objectives.deadline(s)
			if due > s.clock:
				step = mini(step, due - s.clock)
		var old: int = s.period()
		s.clock += step
		minutes -= step
		events.append({"type":"clock", "clock":s.clock})
		for u: Unit in s.units:
			if not u.alive():
				continue
			if u.remaining == 0:
				u.wait = maxi(0, u.wait - step)
			else:
				u.remaining -= step
				if u.remaining == 0:
					u.clear_status()
					events.append({"type":"expiry", "unit":u.serial})
		for i: int in s.teams.size():
			if s.teams[i].arrival == s.clock:
				s.arrive(i, events)
				# A new unit may act before the previously scheduled turn.
				if stop_at_turn:
					var first := next(s)
					minutes = mini(minutes, first.wait + first.remaining)
		if s.board.remaining > 0:
			s.board.remaining -= step
			if s.board.remaining == 0:
				s.board.offset = 0
				events.append({"type":"water", "offset":0, "remaining":0})
		if s.clock % 60 == 0:
			for side: int in 2:
				settle(s, side, events)
		if old != s.period():
			events.append({"type":"period", "period":s.period()})
		# Arrears and arrivals can meet a condition too (#55).
		s.check_objectives(0, events)
