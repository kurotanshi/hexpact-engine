extends RefCounted

const Model = preload("model.gd")
const Style = preload("res://game/battle/skin.gd")
const B = Model.B
const Movement = preload("res://core/movement.gd")
const State = preload("res://core/battle_state.gd")
const Hex = Model.Hex
const Board = Model.Board
const NONE := Vector2i(-1,-1)

var board: Model.Board
var errors: Array[Dictionary]

func issue(message: String, cell := NONE) -> void:
	errors.append({"message":message,"cell":cell})

func standing(p: Vector2i) -> bool:
	return board.contains(p) and Movement.cost(board.tile(p),{},true) >= 0

func neighbors(p: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i]
	for dir: int in 6:
		var q := Hex.neighbor(p,dir)
		if standing(q) and absi(board.elevation(p)-board.elevation(q)) <= B.tuning.step_height:
			cells.append(q)
	return cells

# Like build_maps.py, the enemy start is a destination, never a shortcut.
func reachable(start: Vector2i, enemy: Vector2i) -> Dictionary:
	var todo := [start]
	var seen := {start:true}
	while not todo.is_empty():
		for q: Vector2i in neighbors(todo.pop_back()):
			if not seen.has(q):
				seen[q] = true
				if q != enemy:
					todo.append(q)
	return seen

func check(model: Model) -> Array[Dictionary]:
	errors = []
	board = model.board()
	var d := model.data
	var crystal: String = Style.terms.crystal.zh
	var master: String = Style.terms.master.zh
	if d.name_zh.strip_edges().is_empty() or d.name_en.strip_edges().is_empty():
		issue("請填寫中英文地圖名稱")
	if d.lighting not in Model.LIGHTS:
		issue("無效的光照設定")
	var clock := RegEx.create_from_string("^([01][0-9]|2[0-3]):[0-5][0-9]$")
	if not clock.search(d.start_time):
		issue("開始時間須為 HH:MM")
	if d.day_cycle_hours < 1:
		issue("日夜週期須為正整數")
	var gems := {}
	for entry: Array in d.crystals:
		var p := Model.point(entry)
		if not board.contains(p) or not board.crystal(p):
			issue("%s 不在對應地形上" % crystal,p)
		elif gems.has(p) or entry[2] not in [-1,0,1]:
			issue("%s 重複或陣營錯誤" % crystal,p)
		else:
			gems[p] = true
	for y: int in board.size.y:
		for x: int in board.size.x:
			var p := Vector2i(x,y)
			if board.elevation(p) < 0 or board.elevation(p) > 9:
				issue("高度超出 0–9",p)
			if board.crystal(p) and not board.owners.has(p):
				issue("%s 地形缺少記錄" % crystal,p)
	if not board.objectives.is_empty():
		var problem := Model.Objectives.error(board.objectives,board)
		if not problem.is_empty():
			issue("勝敗條件無效：%s" % problem)
	var occupied := {}
	for side: int in 2:
		var start := board.starts[side]
		var enemy := board.starts[1-side]
		occupied[start] = true
		if not standing(start) or start == enemy:
			issue("%s %d 起點無法站立或重疊" % [master,side],start)
			continue
		var adjacent := neighbors(start)
		adjacent.erase(enemy)
		if adjacent.size() < 3:
			issue("%s %d 可召喚的鄰格少於三格" % [master,side],start)
		var seen := reachable(start,enemy)
		if not seen.has(enemy) and standing(enemy):
			issue("%s %d 無地面路線通往對方（only flyers）" % [master,side],start)
		var found := false
		for p: Vector2i in gems:
			if seen.has(p):
				found = true
			else:
				issue("%s %d 走不到這個%s" % [master,side,crystal],p)
		if not gems.is_empty() and not found:
			issue("%s %d 無法到達任何%s" % [master,side,crystal],start)
	var counts := [1,1]
	var named := {}
	for u: Dictionary in board.placements:
		var p := Vector2i(u.x,u.y)
		if u.has("id"):
			if not Board.valid_placed_id(u.id,named):
				issue("單位 ID 無效或重複：%s" % str(u.id),p)
			named[u.id] = true
		if u.side not in [0,1] or not B.creatures.has(u.creature):
			issue("未知的陣營或%s" % Style.terms.creature.zh,p)
			continue
		if occupied.has(p) or not board.contains(p) or Movement.cost(board.tile(p),B.creatures[u.creature],true) < 0:
			issue("%s 無法站立或位置重疊" % u.creature,p)
		if u.get("facing",0) < 0 or u.get("facing",0) > 5:
			issue("朝向須為 0–5",p)
		occupied[p] = true
		counts[u.side] += 1
		if counts[u.side] > 25:
			issue("陣營 %d 超過製圖工具的 25 個單位上限" % u.side,p)
	# Third parties are edited as JSON. Only report problems the battle would reject.
	var parsed: Variant = State.parse_teams(board.parties,board.start_time,board.size)
	if parsed is String:
		issue(parsed)
	else:
		# Member ids are unique beside the placement ids checked above, as setup requires.
		for team: Dictionary in parsed:
			for member: Dictionary in team.units:
				if member.has("id"):
					if not Board.valid_placed_id(member.id,named):
						issue("第三方單位 ID 無效或重複：%s" % str(member.id),Vector2i(member.x,member.y))
					named[member.id] = true
		for team: Dictionary in parsed:
			if team.arrival > board.start_time:
				continue
			for member: Dictionary in team.units:
				var p := Vector2i(member.x,member.y)
				if occupied.has(p) or Movement.cost(board.tile(p),B.creatures[member.creature],true) < 0:
					issue("第三方 %s 無法站立或位置重疊" % member.creature,p)
				occupied[p] = true
	return errors
