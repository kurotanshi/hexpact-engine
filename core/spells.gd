extends RefCounted

const B = preload("balance.gd")
const State = preload("battle_state.gd")
const Unit = preload("unit.gd")
const Combat = preload("combat.gd")
const Growth = preload("progression.gd")

static func legal(s: State, u: Unit, effect: Dictionary, target: Variant) -> bool:
	if s.price(u.side, effect) > s.mp[u.side]:
		return false
	if effect.mode == 5:
		return target == null
	if effect.mode == 4:
		return target == u.pos
	if not target is Vector2i or not Combat.reaches(s, u.pos, target, effect):
		return false
	if effect.radius > 0:
		return true # D-9
	var victim: Unit = s.at(target)
	return victim != null and s.allied(victim.side, u.side) == (effect.kind in [1, 3])

static func duration(s: State, u: Unit, effect: Dictionary) -> int:
	return B.minutes[u.stat("magic", s.period()) + effect.correction]

static func status(s: State, u: Unit, victim: Unit, effect: Dictionary, events: Array) -> int:
	var time: int = 0
	if effect.kind == 2:
		time = duration(s, u, effect)
		if time < victim.remaining:
			return 0
	var delta: int = time - victim.remaining
	var gain: int = Growth.score(u, victim, -delta if s.allied(victim.side, u.side) else delta)
	victim.clear_status()
	victim.flags |= effect.get("mask", 0)
	victim.remaining = time
	events.append({"type":"status", "unit":victim.serial, "mask":victim.flags & 7, "remaining":time})
	return gain

static func includes(s: State, effect: Dictionary, target: Vector2i, pos: Vector2i) -> bool:
	return target == pos if effect.radius == 0 else Combat.reaches(s, target, pos, effect, true)

# Called for both spells and basic attacks after validation.
static func resolve(s: State, u: Unit, effect: Dictionary, target: Variant, events: Array) -> int:
	match effect.kind:
		4:
			s.board.tide(1 if effect.variant == 0 else -1)
			events.append({"type":"water", "offset":s.board.offset, "remaining":s.board.remaining})
			return 0
		5:
			for ally: Unit in s.units:
				if ally.alive() and not ally.master() and s.allied(ally.side, u.side):
					ally.change_hp(1, events)
			return 0
		2, 3:
			return status(s, u, s.at(target), effect, events)
	# D-9: snapshot hits, including allies, before any HP changes.
	var hits: Dictionary = {}
	for victim: Unit in s.units:
		if victim.alive() and includes(s, effect, target, victim.pos):
			hits[victim] = Combat.damage(s, u, victim, effect)
	var total: int = 0
	for victim: Unit in hits:
		var change: int = victim.change_hp(-hits[victim], events)
		total += Growth.hp_score(u, victim, change, s.allied(u.side, victim.side))
	return total
