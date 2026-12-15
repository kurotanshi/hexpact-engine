extends RefCounted

const A = preload("../core/actions.gd")
const State = preload("../core/battle_state.gd")
const Board = preload("../core/battle_map.gd")
const Unit = preload("../core/unit.gd")
const B = preload("../core/balance.gd")
const T = preload("../core/timeline.gd")
const H = preload("../core/hex.gd")
const M = preload("../core/movement.gd")
const C = preload("../core/combat.gd")
const S = preload("../core/spells.gd")
const G = preload("../core/progression.gd")

func battle() -> State:
	var map: Board = Board.new()
	map.read("res://tests/maps/small.json")
	var s: State = State.new()
	s.setup(map, 1, [{"id":"class_00"}, {"id":"class_01"}])
	return s

func activate(s: State, u: Unit) -> void:
	for other: Unit in s.units:
		other.wait = 100
	u.wait = 0

func snapshot(s: State) -> Array:
	var result: Array = [s.clock, s.fixed_period, s.winner, s.rng, s.multiplier,
		s.created.duplicate(), s.mp.duplicate(), s.board.owners.duplicate(),
		s.board.offset, s.board.remaining, s.board.size, s.board.starts.duplicate(),
		s.board.terrain.duplicate(true), s.board.heights.duplicate(true)]
	for u: Unit in s.units:
		result.append([u.id, u.serial, u.side, u.pos, u.facing, u.flags, u.hp, u.level,
			u.sat, u.wait, u.remaining, u.adjustment, u.skills.duplicate(), u.species.duplicate()])
	return result
