class_name PactUnit
extends RefCounted

const B = preload("balance.gd")
const DEAD := 0x8000
const CREATURE := 0x4000

var serial: int
var side: int
var id: String
var master_id: String
# The map id of the third-party member this unit came from (#55), or "".
var member_id: String
var pos: Vector2i
var facing: int
var flags: int
var hp: int
var level: int
var sat: int
var wait: int
var remaining: int
var adjustment: int
var skills: Array = []
var species: Array = []
# The spell this unit cast on its last consecutive turns, what it aimed at
# (a unit serial, a tile or null) and how many times in a row (#91).
var streak_spell: String = ""
var streak_target: Variant = null
var streak: int = 0

func clone() -> PactUnit:
	var copy: PactUnit = get_script().new()
	copy.serial = serial
	copy.side = side
	copy.id = id
	copy.master_id = master_id
	copy.member_id = member_id
	copy.pos = pos
	copy.facing = facing
	copy.flags = flags
	copy.hp = hp
	copy.level = level
	copy.sat = sat
	copy.wait = wait
	copy.remaining = remaining
	copy.adjustment = adjustment
	copy.skills = skills.duplicate()
	copy.species = species.duplicate()
	copy.streak_spell = streak_spell
	copy.streak_target = streak_target
	copy.streak = streak
	return copy

# #91: the CPU may cast one spell on one target this many times in a row.
const STREAK_LIMIT := 5

# A living unit on the tile is the target, so a target that moves stays the same.
static func aim(s: RefCounted, target: Variant) -> Variant:
	if target is Vector2i:
		var victim: PactUnit = s.at(target)
		return victim.serial if victim != null else target
	return target

# GDScript refuses == between an int and a Vector2i.
static func same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b

func record_cast(kind: String, spell: String, aimed: Variant) -> void:
	if kind != "cast":
		streak_spell = ""
		streak_target = null
		streak = 0
	elif spell == streak_spell and same(aimed, streak_target):
		streak = mini(streak + 1, STREAK_LIMIT)
	else:
		streak_spell = spell
		streak_target = aimed
		streak = 1

func worn_out(spell: String, aimed: Variant) -> bool:
	return streak >= STREAK_LIMIT and spell == streak_spell and same(aimed, streak_target)

func master() -> bool:
	return (flags & CREATURE) == 0

func alive() -> bool:
	return (flags & DEAD) == 0 and hp > 0

func stat(key: String, period: int = 0) -> int:
	if master():
		return B.classes[id].adjustments[adjustment][key]
	var row: Dictionary = B.creatures[id]
	if key == "move":
		return row.move
	var base: int = row.levels[level - 1][key]
	return base if key == "speed" else base + B.cycle[row.cycle][period]

func basic() -> Dictionary:
	# D-6
	return B.basics[B.classes[id].type_code if master() else B.creatures[id].basic]

func element() -> int:
	return 0 if master() else 1 + ["earth", "water", "fire", "sky"].find(B.creatures[id].element)

func upkeep() -> int:
	return 0 if master() else (B.creatures[id].summon_mp + 7) >> 3

func clear_status() -> void:
	flags &= ~7
	remaining = 0

func change_hp(delta: int, events: Array) -> int:
	var before: int = hp
	hp = clampi(hp + delta, 0, 10)
	events.append({"type":"hp", "unit":serial, "delta":hp - before, "hp":hp})
	if hp == 0:
		flags |= DEAD
		events.append({"type":"death", "unit":serial})
	return hp - before
