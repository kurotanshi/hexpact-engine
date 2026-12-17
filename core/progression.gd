extends RefCounted

const B = preload("balance.gd")
const Unit = preload("unit.gd")

static func weight(u: Unit) -> int:
	# D-10
	return B.tuning.master_weight if u.master() else B.creatures[u.id].summon_mp << (u.level - 1)

static func score(u: Unit, target: Unit, delta: int) -> int:
	if u.master():
		return 0
	var denominator: int = weight(u) * B.sat[u.element()][target.element()]
	return (weight(target) * delta * 3 + denominator - 1) / denominator

# Pass friendly when third parties make allies differ from sides.
static func hp_score(u: Unit, target: Unit, change: int, friendly: Variant = null) -> int:
	# D-10: only HP lost by enemies or restored to allies.
	if friendly == null:
		friendly = u.side == target.side
	if (change > 0) != friendly:
		return 0
	return score(u, target, absi(change) * B.tuning.minutes_per_hp)

static func award(u: Unit, total: int, events: Array) -> void:
	# Named creatures (#62) never level up; a later chapter uses a stronger kind.
	if u.master() or total == 0 or B.named(u.id):
		return
	u.sat += total
	while u.level < 3 and u.sat >= 100:
		u.sat -= 100
		u.level += 1
	u.sat = mini(u.sat, 100)
	events.append({"type":"sat", "unit":u.serial, "gain":total, "level":u.level, "sat":u.sat})
