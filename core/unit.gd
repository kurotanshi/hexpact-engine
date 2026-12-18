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
# The spell this unit last cast and how many turns in a row (#91).
# ponytail: kept out of snapshots so replay hashes stay put; a load restarts the count.
var cast_id: String = ""
var cast_streak: int = 0
# Turns in a row this unit cast a spell that puts a status on an enemy (kind 2).
var control_streak: int = 0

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
	copy.cast_id = cast_id
	copy.cast_streak = cast_streak
	copy.control_streak = control_streak
	return copy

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
