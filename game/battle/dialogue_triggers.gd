extends RefCounted

const Snapshot = preload("res://core/battle_save.gd")
const Campaign = preload("../campaign.gd")
const Board = preload("res://core/battle_map.gd")
const Unit = preload("res://core/unit.gd")
const Actions = preload("res://core/actions.gd")
const B = preload("res://core/balance.gd")
const Grid = preload("grid.gd")
const Hex = preload("res://core/hex.gd")

var names: Dictionary
var entries: Array = []

func _init(roster: Dictionary) -> void:
	names = roster

func load_entries(stage: String, source: Variant, board: Board, campaign: Campaign, lang: String) -> void:
	if not source is Array:
		push_warning(stage+".battle must be an array")
		return
	var seen := {}
	for i: int in source.size():
		var entry: Variant = B.integers(source[i])
		var path := "%s.battle[%d]" % [stage,i]
		if not entry is Dictionary or not entry.get("id") is String or entry.id.strip_edges().is_empty() or seen.has(entry.id):
			push_warning(path+" missing or duplicate trigger ID")
			continue
		# Entries whose requires fail for this story never play in this battle.
		# They are skipped before the checks, since a team removed by the same
		# requires leaves their condition naming nobody on this board.
		if not campaign.allows(entry):
			seen[entry.id] = true
			continue
		if not entry.get("when") is Dictionary or not valid_condition(entry.when,board):
			push_warning(path+" invalid condition "+str(entry.get("when")))
			continue
		if entry.has("camera") and entry.camera not in present(board):
			push_warning(path+" camera must name a master, hero or placed unit")
			continue
		if not entry.get("lines") is Array or entry.lines.is_empty() or campaign.localized(entry.lines,lang,false).size()!=entry.lines.size():
			push_warning(path+" invalid dialogue lines")
			continue
		seen[entry.id] = true
		entries.append(entry)

# Masters on stage, hero for master_00, the IDs of placed units, then the
# characters that named third-party units stand for ("as").
func present(board: Board) -> Array:
	var ids := [names[0].id,names[1].id]
	if "master_00" in ids:
		ids.append("hero")
	ids.append_array(board.placed_ids())
	ids.append_array(characters(board.parties))
	return ids

# The master record IDs that third-party units stand for, in map order.
static func characters(parties: Variant) -> Array:
	var ids := []
	if parties is Array:
		for party: Variant in parties:
			for member: Variant in party.get("units",[]) if party is Dictionary and party.get("units") is Array else []:
				if member is Dictionary and member.get("as") is String:
					ids.append(member.as)
	return ids

# The character a third-party unit stands for, or "". A named creature
# appears once in its team, so the team and species tell the member apart.
static func character(state: PactBattle, u: Unit) -> String:
	if u.side<2 or u.side-2>=state.teams.size():
		return ""
	for member: Dictionary in state.teams[u.side-2].units:
		if member.creature==u.id and member.get("as") is String:
			return member.as
	return ""

func valid_condition(condition: Dictionary, board: Board) -> bool:
	var ids := present(board)
	match condition.get("type"):
		"attack","adjacent":
			var attack: bool = condition.type=="attack"
			var first: Variant = condition.get("by" if attack else "a")
			var second: Variant = condition.get("target" if attack else "b")
			if first not in ids or second not in ids or not condition.get("melee",false) is bool:
				return false
			# Twin masters cannot be told apart, but placed units always can.
			var placed := board.placed_ids()
			var distinct: bool = ids[0]!=ids[1] or (first in placed and second in placed)
			return distinct and ("master_00" if first=="hero" else first)!=("master_00" if second=="hero" else second)
		"master_hp":
			return condition.get("at_most") in range(1,B.tuning.start_hp) and condition.has("side")!=condition.has("target") and (condition.get("side") in [0,1] or condition.get("target") in ids)
		"death":
			return condition.get("target") in ids and not condition.has("side")
		"pylon":
			var pos: Variant = condition.get("pos")
			return condition.get("by") in [0,1] and Snapshot.point(pos,board.size) and board.crystal(Vector2i(pos[0],pos[1]))
	return false

# A master by ID, hero for master_00, or a placed unit by its map ID.
func master_for(state: PactBattle, id: Variant, include_dead: bool = false) -> Unit:
	if not id is String:
		return null
	var serial := state.board.placed_serial(id)
	if serial>=2 and serial<state.units.size():
		var placed: Unit = state.units[serial]
		return placed if include_dead or placed.alive() else null
	for unit: Unit in state.units:
		if unit.side>=2 and character(state,unit)==id and (include_dead or unit.alive()):
			return unit
	if names[0].id==names[1].id:
		return null
	if id=="hero":
		id = "master_00"
	for side: int in 2:
		if names[side].id==id and (include_dead or state.units[side].alive()):
			return state.units[side]
	return null

func subject(state: PactBattle, actor: Unit, condition: Dictionary, events: Array) -> Vector2i:
	match condition.get("type"):
		"attack":
			var victim := master_for(state,condition.get("target"))
			if not victim or victim==actor or actor!=master_for(state,condition.get("by")):
				return Grid.NONE
			var melee: Variant = condition.get("melee",false)
			if not melee is bool or (melee and Hex.distance(actor.pos,victim.pos)!=1):
				return Grid.NONE
			var action: Dictionary = events.back()
			var strike: Dictionary = actor.basic() if action.kind=="attack" else B.spells[action.id]
			if strike.kind==0 and Actions.Spells.includes(state,strike,action.target,victim.pos):
				return victim.pos
		"adjacent":
			var a := master_for(state,condition.get("a"))
			var b := master_for(state,condition.get("b"))
			if a and b and Hex.distance(a.pos,b.pos)==1:
				return a.pos
		"master_hp":
			if condition.has("side")==condition.has("target") or condition.get("at_most") not in range(1,B.tuning.start_hp):
				return Grid.NONE
			var master := master_for(state,condition.get("target"))
			if condition.get("side") in [0,1]:
				master = state.units[int(condition.side)]
			if master and master.alive() and master.hp<=condition.at_most:
				return master.pos
		"death":
			var fallen := master_for(state,condition.get("target"),true)
			if fallen and not fallen.alive() and not condition.has("side"):
				for event: Dictionary in events:
					if event.type=="death" and event.unit==fallen.serial:
						return fallen.pos
		"pylon":
			if condition.get("by") not in [0,1] or not condition.get("pos") is Array:
				return Grid.NONE
			for event: Dictionary in events:
				if event.type=="capture" and condition.by==event.side and condition.pos==[event.pos.x,event.pos.y]:
					return event.pos
	return Grid.NONE

# The other unit in a two-party condition, for the second camera point.
func partner(state: PactBattle, condition: Dictionary) -> Vector2i:
	var other: Unit = null
	match condition.get("type"):
		"attack": other = master_for(state,condition.get("by"))
		"adjacent": other = master_for(state,condition.get("b"))
	return other.pos if other else Grid.NONE

# Where the camera looks first: the entry's camera unit when it names one.
func camera_target(state: PactBattle, entry: Dictionary) -> Vector2i:
	var unit := master_for(state,entry.get("camera"),true)
	return unit.pos if unit else Grid.NONE
