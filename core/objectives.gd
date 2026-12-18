extends RefCounted

# Battle objectives (#55). A map or a campaign stage may declare
# {"win": [...], "lose": [...]} from the first side's view: a met win
# condition makes side 0 the winner, a met lose condition side 1. A master's
# death still ends the battle first (D-15). Without objectives nothing here runs.

const B = preload("balance.gd")
const Board = preload("battle_map.gd")
const LISTS := ["win","lose"]
const KEYS := {
	"survive_until": ["type","minutes","text"],
	"reach": ["type","tiles","side","unit","master","text"],
	"unit_dead": ["type","unit","text"],
}

# "" when the objectives are valid for this board, else the reason.
static func error(value: Variant, board: Board) -> String:
	if not value is Dictionary:
		return "objectives must be an object"
	var conditions := 0
	for key: Variant in value:
		if key not in LISTS:
			return "objectives has an unknown key %s" % str(key)
		if not value[key] is Array:
			return "objectives.%s must be an array" % key
		for i: int in value[key].size():
			var problem := condition_error(value[key][i], board)
			if not problem.is_empty():
				return "objectives.%s[%d] %s" % [key,i,problem]
			conditions += 1
	return "" if conditions>0 else "objectives needs at least one condition"

static func condition_error(condition: Variant, board: Board) -> String:
	if not condition is Dictionary or condition.get("type") not in KEYS:
		return "needs a type: %s" % ", ".join(KEYS.keys())
	for key: Variant in condition:
		if key not in KEYS[condition.type]:
			return "has an unknown key %s" % str(key)
	if condition.has("text") and not condition.text is Dictionary:
		return "text must be an object of languages"
	match condition.type:
		"survive_until":
			if not condition.get("minutes") is int or condition.minutes<1:
				return "minutes must be a positive integer"
		"reach":
			var tiles: Variant = condition.get("tiles")
			if not tiles is Array or tiles.is_empty():
				return "tiles must list at least one [x, y]"
			var seen := {}
			for tile: Variant in tiles:
				if not tile is Array or tile.size()!=2 or not tile[0] is int or not tile[1] is int or not board.contains(Vector2i(tile[0],tile[1])):
					return "has a tile outside the map %s" % str(tile)
				if seen.has(tile):
					return "lists %s twice" % str(tile)
				seen[tile] = true
			if condition.has("side")==condition.has("unit"):
				return "needs either side or unit"
			if condition.has("side") and not condition.side in [0,1]:
				return "side must be 0 or 1"
			if condition.has("master") and (not condition.master is bool or not condition.has("side")):
				return "master must be a boolean beside side"
			if condition.has("unit") and not known(condition.unit, board):
				return "names an unknown unit %s" % str(condition.unit)
		"unit_dead":
			if not known(condition.get("unit"), board):
				return "names an unknown unit %s" % str(condition.get("unit"))
	return ""

# A unit an objective can name: a placed unit's or a third-party member's id.
static func known(id: Variant, board: Board) -> bool:
	return id is String and (board.placed_serial(id)>=0 or not member(board.parties, id).is_empty())

# [team, member] of the third-party member with this id, or [].
static func member(parties: Variant, id: Variant) -> Array:
	if not parties is Array or not id is String:
		return []
	for i: int in parties.size():
		var team: Variant = parties[i]
		var units: Variant = team.get("units") if team is Dictionary else null
		for j: int in units.size() if units is Array else 0:
			if units[j] is Dictionary and units[j].get("id")==id:
				return [i,j]
	return []

# The objectives without conditions on units this board no longer has, such as
# a third-party team a stage's requires left home or a free battle's teams.
static func trim(value: Variant, board: Board) -> Dictionary:
	var result := {}
	if not value is Dictionary:
		return result
	var present := func(condition: Variant) -> bool:
		return not condition is Dictionary or not condition.has("unit") or known(condition.unit, board)
	for key: String in LISTS:
		if value.get(key) is Array:
			var kept: Array = value[key].filter(present)
			if not kept.is_empty():
				result[key] = kept
	return result

# Only the conditions that are valid on this board, such as a map editor's
# preview without its units; {} when none are left.
static func valid(value: Variant, board: Board) -> Dictionary:
	var result := {}
	if not value is Dictionary:
		return result
	for key: String in LISTS:
		if value.get(key) is Array:
			var kept: Array = value[key].filter(func(condition: Variant) -> bool: return condition_error(condition, board).is_empty())
			if not kept.is_empty():
				result[key] = kept
	return result

# The unit an id names, alive or dead, or null before its team arrives or when
# it found no free tile on arrival. A member's unit carries its id.
static func unit_for(s: RefCounted, id: Variant) -> RefCounted:
	var serial: int = s.board.placed_serial(id)
	if serial>=2:
		return s.units[serial] if serial<s.units.size() else null
	if not id is String or id.is_empty():
		return null
	for u: RefCounted in s.units:
		if u.side>=2 and u.member_id==id:
			return u
	return null

static func met(s: RefCounted, condition: Dictionary) -> bool:
	match condition.type:
		"survive_until":
			return s.clock-s.board.start_time>=condition.minutes
		"reach":
			var tiles := {}
			for tile: Array in condition.tiles:
				tiles[Vector2i(tile[0],tile[1])] = true
			if condition.has("unit"):
				var u: RefCounted = unit_for(s, condition.unit)
				return u!=null and u.alive() and tiles.has(u.pos)
			if condition.get("master",false):
				return s.units[condition.side].alive() and tiles.has(s.units[condition.side].pos)
			for u: RefCounted in s.units:
				if u.alive() and s.camp(u.side)==condition.side and tiles.has(u.pos):
					return true
		"unit_dead":
			var u: RefCounted = unit_for(s, condition.unit)
			return u!=null and not u.alive()
	return false

# The first met condition of a list, or -1.
static func first(s: RefCounted, key: String) -> int:
	var conditions: Array = s.board.objectives.get(key,[])
	for i: int in conditions.size():
		if met(s, conditions[i]):
			return i
	return -1

# The battle's clock when the earliest unmet time condition comes due, or -1.
static func deadline(s: RefCounted) -> int:
	var due := -1
	for key: String in LISTS:
		for condition: Dictionary in s.board.objectives.get(key,[]):
			if condition.type=="survive_until":
				var at: int = s.board.start_time+condition.minutes
				if at>s.clock and (due<0 or at<due):
					due = at
	return due
