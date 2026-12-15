extends RefCounted

const B = preload("balance.gd")
const State = preload("battle_state.gd")
const Unit = preload("unit.gd")
const Hex = preload("hex.gd")

static func reaches(s: State, a: Vector2i, b: Vector2i, effect: Dictionary, spread: bool = false) -> bool:
	if not s.board.contains(a) or not s.board.contains(b):
		return false
	var d: int = Hex.distance(a, b)
	if d == 0:
		return effect.mode != 4
	var mode: int = 2 if spread else effect.mode
	var limit: int = effect.radius if spread else effect.range
	var start: int = s.board.elevation(a)
	var h: int = s.board.elevation(b) - start
	if d + (h if mode == 1 else absi(h)) / 2 > limit:
		return false
	if mode == 0 or mode == 3:
		return true
	# D-7: compare all heights in units of 1/d².
	var arc: int = effect.arc if mode == 1 else 0
	var lift: int = 1 if spread else 2
	for i: int in range(1, d):
		var p: Vector2i = Hex.sample(a, b, i, d)
		if not s.board.contains(p) or s.board.tile(p) == 16:
			return false
		if s.board.tile(p) == 11:
			continue
		var ray: int = (start + lift) * d * d + h * i * d + arc * i * (d - i)
		var obstacle: int = s.board.elevation(p)
		if not spread and s.at(p) != null:
			obstacle += 4
		if obstacle * d * d > ray:
			return false
	return true

# D-8. Element zero denotes a master on either side.
static func affinity_index(attacker: int, defender: int) -> int:
	if attacker == 0 or defender == 0:
		return B.tuning.neutral_affinity
	return B.elements[attacker - 1][defender - 1]

static func affinity(attacker: int, defender: int) -> String:
	var value := affinity_index(attacker, defender)
	if value == B.tuning.neutral_affinity:
		return "neutral"
	if attacker == defender:
		return "resisted"
	return "strong" if value > B.tuning.neutral_affinity else "weak"

static func beats(element: int, reverse: bool = false) -> int:
	for other: int in range(1, B.elements.size() + 1):
		if (affinity(other, element) if reverse else affinity(element, other)) == "strong":
			return other
	return 0

static func damage(s: State, u: Unit, target: Unit, effect: Dictionary) -> int:
	var period: int = s.period()
	var amount: int
	if effect.kind == 1:
		amount = (-(B.curve(u.stat("magic", period) + effect.correction + 5) + 127)) >> 8
	else:
		var physical: bool = effect.variant == 0
		var diff: int = u.stat("attack" if physical else "magic", period)
		diff -= target.stat("defense" if physical else "resistance", period)
		var affinity := affinity_index(u.element(),target.element())
		var index: int = diff + effect.correction + affinity
		if effect.radius == 0:
			index += B.facing[target.facing][Hex.direction(target.pos, u.pos)]
			# D-HEIGHT uses the action's range even against an adjacent target.
			if effect.kind == 0 and effect.range > 1:
				var dh: int = s.board.elevation(u.pos) - s.board.elevation(target.pos)
				var cap: int = B.tuning.height_cap
				index += clampi(dh * B.tuning.height_per_level, -cap, cap)
		var pct: int = B.terrain[s.board.tile(target.pos)].damage_pct
		var fixed: int = B.curve(index) * pct / 100
		amount = mini(10, (fixed + 127) >> 8)
	if s.multiplier != null:
		amount = (amount * s.multiplier + 5) / 10
	return amount
