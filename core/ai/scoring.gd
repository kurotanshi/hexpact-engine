extends RefCounted

const B = preload("../balance.gd")
const State = preload("../battle_state.gd")
const Unit = preload("../unit.gd")
const Board = preload("../battle_map.gd")
const Hex = preload("../hex.gd")
const Movement = preload("../movement.gd")
const Combat = preload("../combat.gd")
const Spells = preload("../spells.gd")
const Objectives = preload("../objectives.gd")
static var duplicates: Array = B.table("ai_duplicates")

# Per generation. The actor moves only on this private preview.
var s: State
var u: Unit
var weights: Dictionary = B.tuning.ai
var mean: Vector2i
var goals: Array[Vector2i] = []
var load_mp: int = 0
var reserve: int = 0
var income: int
var upkeep: int = 0
var elements: Dictionary = {}
var counts: Dictionary = {}
var area_scores: Dictionary = {}
# Serials of enemy units worth a master's kill to this side (#55): one whose
# death wins, or one that would make this side lose by reaching its tiles.
var marked: Dictionary = {}
# Serials of enemy units whose death would make this side lose; never killed.
var spared: Dictionary = {}
# Tiles where this unit's arrival ends the battle: 1 when its side wins, -1 when it loses.
var decisive: Dictionary = {}

static func coordinates(p: Vector2i) -> Vector2i:
	return Vector2i(2 * p.x + (p.y & 1), 2 * p.y)

func _init(state: State, actor: int) -> void:
	s = state
	u = s.units[actor]
	var enemies: int = 0
	var highest: int = 0
	for other: Unit in s.units:
		if not other.alive():
			continue
		if not s.allied(other.side, u.side):
			mean += coordinates(other.pos)
			enemies += 1
			if other.master():
				goals.append(other.pos)
		elif other.side == u.side and not other.master():
			var row: Dictionary = B.creatures[other.id]
			highest = maxi(highest, row.summon_mp)
			upkeep += other.upkeep()
			elements[row.element] = elements.get(row.element, 0) + other.upkeep()
			counts[other.id] = counts.get(other.id, 0) + 1
			for id: String in other.skills:
				load_mp += B.spells[id].mp
	if enemies > 0:
		mean /= enemies
	if u.side < 2:
		var master: Unit = s.units[u.side]
		reserve = mini(master.stat("max_mp"), load_mp + highest)
		income = master.stat("magic") * (2 + s.board.owners.values().count(u.side)) - upkeep
	else:
		# Third parties cast for free, so penalty() never charges them.
		income = 1
	for y: int in s.board.size.y:
		for x: int in s.board.size.x:
			var p: Vector2i = Vector2i(x, y)
			if contested(p):
				goals.append(p)
	if not s.board.objectives.is_empty():
		objective_goals()

# #55: the side a met condition favours heads for its tiles and targets; the
# other side guards them. A unit an objective sends somewhere goes only there.
# Whichever side the CPU plays, it hunts the enemy units that could make it
# lose and spares those whose death would; it never turns on its own camp.
func objective_goals() -> void:
	var camp: int = s.camp(u.side)
	if camp < 0:
		return
	var only: Array[Vector2i] = []
	for key: String in Objectives.LISTS:
		var gainer: int = 0 if key == "win" else 1
		for condition: Dictionary in s.board.objectives.get(key, []):
			if condition.type == "reach":
				var tiles: Array[Vector2i] = []
				for tile: Array in condition.tiles:
					tiles.append(Vector2i(tile[0], tile[1]))
				# The list, not the arriving camp, says who gains when it arrives.
				var reacher: Unit = null
				if condition.has("unit"):
					reacher = Objectives.unit_for(s, condition.unit)
					if reacher == null or not reacher.alive():
						continue
				elif condition.get("master", false):
					reacher = s.units[condition.side]
				var arriving: int = s.camp(reacher.side) if reacher != null else condition.side
				if arrives(condition):
					for tile: Vector2i in tiles:
						decisive[tile] = 1 if camp == gainer else -1
				if camp == gainer:
					if reacher == u:
						only.append_array(tiles)
					elif reacher == null and arriving == camp:
						goals.append_array(tiles)
					continue
				# Its arrival would make this side lose. Our own units keep away
				# (decisive); others guard the tiles and hunt the enemies who
				# could arrive, every unit of that camp when no one is named.
				if arriving == camp or reacher == u:
					continue
				goals.append_array(tiles)
				for v: Unit in s.units:
					if v.alive() and (v == reacher if reacher != null else s.camp(v.side) == arriving):
						if reacher != null:
							goals.append(v.pos)
						marked[v.serial] = true
			elif condition.type == "unit_dead":
				var target: Unit = Objectives.unit_for(s, condition.unit)
				if target == null or not target.alive() or s.camp(target.side) == gainer:
					continue
				if camp != gainer:
					# Its death would make this side lose: guard it, never kill it.
					spared[target.serial] = true
				if target != u:
					goals.append(target.pos)
				if camp == gainer:
					marked[target.serial] = true
	if not only.is_empty():
		goals = only

# Whether this unit standing on a reach condition's tiles meets it.
func arrives(condition: Dictionary) -> bool:
	if condition.has("unit"):
		return Objectives.unit_for(s, condition.unit) == u
	if condition.get("master", false):
		return u.serial == condition.side
	return s.camp(u.side) == condition.side

func contested(p: Vector2i) -> bool:
	var owner: int = s.claimant(u.side)
	return owner != State.NO_CLAIM and s.board.crystal(p) and s.board.owners.get(p, -1) != owner

func position(p: Vector2i, spent: int) -> int:
	var distance: int = Hex.distance(p, goals[0])
	for goal: Vector2i in goals:
		distance = mini(distance, Hex.distance(p, goal))
	var tile: int = s.board.tile(p)
	# Ending the battle on a tile weighs like a master kill, enough for D-14's single candidate.
	return (weights.hp * weights.master_kill * decisive.get(p, 0) + weights.crystal * int(contested(p)) + weights.defense * (100 - B.terrain[tile].damage_pct)
		- weights.distance * distance - weights.movement * spent - weights.poison * int(tile == 5))

func separation(p: Vector2i) -> int:
	var delta: Vector2i = (coordinates(p) - mean).abs()
	return delta.x + delta.y

func facing(cmd: Dictionary) -> int:
	var p: Vector2i = cmd.dest
	if cmd.kind in ["cast", "attack"] and cmd.target != null and cmd.target != p:
		return Hex.direction(p, cmd.target)
	var best: int = -1
	var result: int = 0
	for direction: int in 6:
		var q: Vector2i = p
		for step: int in 6:
			q = Hex.neighbor(q, direction)
		if not s.board.contains(q):
			q = Hex.neighbor(p, direction)
			if not s.board.contains(q):
				q = p
		var score: int = (separation(q) + 64) / 6
		if score > best:
			best = score
			result = direction
	return result

# §8.2. Only affordable actions reach this function during generation.
func penalty(cost: int, extra: int) -> int:
	if u.side >= 2:
		return 0
	var left: int = s.mp[u.side] - cost
	if left < 0:
		return -2000000000
	var net: int = income - extra
	if net <= 0:
		return -100000
	var hours: int = maxi(0, reserve - left) / net
	if left < load_mp and left < reserve:
		var gap: int = load_mp - left
		hours += gap * gap * (60 - s.clock % 60) * 25 / (30 * load_mp * load_mp)
	return -120 * cost * hours - 300 * extra

func landing(p: Vector2i) -> int:
	return (weights.landing_defense * (100 - B.terrain[s.board.tile(p)].damage_pct)
		+ weights.landing_crystal * int(contested(p)))

func species_scores() -> Dictionary:
	var scores: Dictionary = {}
	if not u.master():
		return scores
	# Both layers depend only on tile and ownership. Reduce identical terrain first.
	var maxima: Dictionary = {}
	for y: int in s.board.size.y:
		for x: int in s.board.size.x:
			var p: Vector2i = Vector2i(x, y)
			var tile: int = s.board.tile(p)
			maxima[tile] = maxi(maxima.get(tile, 0), landing(p))
	for id: String in B.creatures:
		var row: Dictionary = B.creatures[id]
		if not u.species.has(id) or row.summon_mp > s.mp[u.side]:
			continue
		var e: int = elements.get(row.element, 0)
		var factor: int = 256 if e <= (upkeep + 3) / 4 else (896 - 512 * e / upkeep) / 3
		var index: int = mini(counts.get(id, 0), duplicates.size() - 1)
		var value: int = weights.timing * row.timing * duplicates[index] / 256
		value = value * factor / 256
		value = value * (800 + s.roll() % 500) / 1000
		var a: int = 0
		var b: int = 0
		for tile: int in maxima:
			if Movement.cost(tile, row, true) >= 0:
				a = weights.layer_value * 1024 / weights.normalization
				b = maxi(b, maxima[tile])
		scores[id] = (value + penalty(row.summon_mp, row.upkeep)) * a / 768 + b
	return scores

func hp_value(v: Unit, effect: Dictionary) -> int:
	var amount: int = maxi(v.hp - 10, Combat.damage(s, u, v, effect))
	if amount >= v.hp:
		amount = v.hp + (weights.master_kill if v.master() or marked.has(v.serial) else weights.creature_kill)
		if spared.has(v.serial) and not s.allied(v.side, u.side):
			amount = -amount
	return weights.hp * (-amount if s.allied(v.side, u.side) else amount)

# Spread ignores intervening units. Only the caster changes tiles.
func area_value(effect: Dictionary, center: Vector2i) -> int:
	var scores: Dictionary = area_scores.get_or_add(effect.id,{})
	if not scores.has(center):
		var total: int = 0
		for v: Unit in s.units:
			if v != u and v.alive() and Combat.reaches(s, center, v.pos, effect, true):
				total += hp_value(v, effect)
		scores[center] = total
	return scores[center]

func area_targets() -> Dictionary:
	var targets: Dictionary = {}
	for id: String in u.skills:
		if not B.spells.has(id):
			continue
		var effect: Dictionary = B.spells[id]
		if effect.radius == 0 or effect.mode == 4 or s.price(u.side, effect) > s.mp[u.side]:
			continue
		# Targeted area spells have radius one. A center must hit
		# an enemy and beat waiting even before possible self damage.
		var centers: Dictionary = {}
		var resource: int = penalty(effect.mp, 0)
		for v: Unit in s.units:
			if not v.alive() or s.allied(v.side, u.side):
				continue
			for i: int in 7:
				var p: Vector2i = v.pos if i == 6 else Hex.neighbor(v.pos, i)
				if s.board.contains(p) and area_value(effect, p) + resource > 0:
					centers[p] = true
		var ordered: Array = centers.keys()
		ordered.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
		targets[id] = ordered
	return targets

func effect_value(effect: Dictionary, target: Variant) -> int:
	match effect.kind:
		0, 1:
			if effect.radius == 0:
				return hp_value(s.at(target), effect)
			return area_value(effect, target) + (hp_value(u, effect) if Combat.reaches(s, target, u.pos, effect, true) else 0)
		2:
			return weights.status_minute * maxi(0, Spells.duration(s, u, effect) - s.at(target).remaining)
		3:
			return weights.status_minute * s.at(target).remaining
		4:
			var after: Board = s.board.clone()
			after.tide(1 if effect.variant == 0 else -1)
			var delta: int = 0
			# All cells with the same depth transition share the same score.
			var changes: Dictionary = {}
			for y: int in after.size.y:
				for x: int in after.size.x:
					var p: Vector2i = Vector2i(x, y)
					var pair := Vector2i(s.board.tile(p), after.tile(p))
					if pair.x != pair.y:
						changes[pair] = changes.get(pair, 0) + 1
			for pair: Vector2i in changes:
				for v: Unit in s.units:
					if v.alive():
						var profile: Dictionary = B.creatures.get(v.id, {})
						var change: int = (int(Movement.cost(pair.y, profile, true) >= 0)
							- int(Movement.cost(pair.x, profile, true) >= 0))
						delta += changes[pair] * (change if s.allied(v.side, u.side) else -change)
			return weights.water_tile * delta
		5:
			var count: int = 0
			for v: Unit in s.units:
				if v.alive() and s.allied(v.side, u.side) and not v.master() and v.hp < 10:
					count += 1
			return weights.hp * count
	return 0
