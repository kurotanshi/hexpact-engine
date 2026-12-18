extends RefCounted

const Model = preload("res://tools/map_editor/model.gd")
const Tool = Model.Tool
const Board = preload("res://core/battle_map.gd")
const State = preload("res://core/battle_state.gd")
const Actions = preload("res://core/actions.gd")
const Snapshot = preload("res://core/battle_save.gd")

func test_demo_round_trip() -> bool:
	var folder := "res://themes/demo/maps/"
	var handle := FileAccess.create_temp(FileAccess.WRITE, "hex-map-test", "json")
	var temp := handle.get_path_absolute()
	handle.close()
	var count := 0
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() != "json":
			continue
		var m := Model.new()
		if m.open(folder+file) != OK or m.save(temp) != OK:
			return false
		var identical := FileAccess.get_file_as_bytes(folder+file) == FileAccess.get_file_as_bytes(temp)
		var runtime := Board.new()
		runtime.read(temp)
		if not identical or m.board().terrain != runtime.terrain or m.board().starts != runtime.starts:
			return false
		count += 1
	return count > 0

func test_editor_history() -> bool:
	var m := Model.new()
	var p := Vector2i(2,3)
	m.stamp(Tool.PAINT,p,"terrain_sand")
	m.begin()
	m.stamp(Tool.RAISE,p,null,2)
	m.stamp(Tool.RAISE,p+Vector2i.RIGHT,null,2)
	m.finish()
	m.stamp(Tool.CRYSTAL,p)
	var edited := m.data.duplicate(true)
	if m.data.heights[3][2] != 1 or m.data.crystals.size() != 2:
		return false
	m.undo()
	if m.data.terrain[3][2] != "terrain_sand" or m.data.crystals.size() != 1:
		return false
	m.undo()
	if m.data.heights[3][2] != 0:
		return false
	m.undo()
	if m.dirty():
		return false
	for i: int in 3:
		m.redo()
	return m.data == edited

func test_fill_resize_placements() -> bool:
	var m := Model.new()
	m.stamp(Tool.FILL,Vector2i.ZERO,"terrain_grass")
	m.stamp(Tool.LEVEL,Vector2i(3,2),6)
	m.stamp(Tool.UNIT,Vector2i(3,2),{"side":1,"creature":"sky_1","facing":4})
	m.stamp(Tool.START,Vector2i(2,2),0)
	var original := m.data.duplicate(true)
	m.properties({"width":15,"height":10,"name_en":"Test"})
	if m.data.terrain[9][14] != Model.PLAIN or m.data.heights[9][14] != 0:
		return false
	if m.data.terrain[8][12] != "terrain_grass" or m.data.heights[2][3] != 6:
		return false
	m.properties({"width":3,"height":3})
	if not m.data.units.is_empty() or not m.data.crystals.is_empty():
		return false
	m.undo()
	m.undo()
	return m.data == original and m.data.starts[0] == [2,2] and m.data.units[0].facing == 4

const Validation = preload("res://tools/map_editor/validation.gd")

func found(errors: Array, p: Vector2i, message: String) -> bool:
	for error: Dictionary in errors:
		if error.cell == p and message in error.message:
			return true
	return false

func test_editor_crystal_count_is_optional() -> bool:
	var m := Model.new()
	var check := Validation.new()
	m.stamp(Tool.CRYSTAL,Vector2i(6,4))
	assert(m.data.crystals.is_empty() and check.check(m).is_empty())
	for i: int in 17:
		m.stamp(Tool.CRYSTAL,Vector2i(i % 9,i / 9))
	return m.data.crystals.size()==17 and check.check(m).is_empty()

func test_editor_validation() -> bool:
	var m := Model.new()
	var check := Validation.new()
	if not check.check(m).is_empty():
		return false
	var start := Model.point(m.data.starts[0])
	m.stamp(Tool.LEVEL,start,9)
	var errors := check.check(m)
	if not found(errors,start,"only flyers") or not found(errors,start,"任何"+Validation.Style.terms.crystal.zh):
		return false
	m.undo()
	m.data.crystals.append([0,0,-1])
	m.data.heights[0][1] = 10
	m.stamp(Tool.PAINT,Vector2i(4,4),"terrain_depth3")
	m.stamp(Tool.UNIT,Vector2i(4,4),{"creature":"fire_1","side":1,"facing":2})
	errors = check.check(m)
	return found(errors,Vector2i.ZERO,Validation.Style.terms.crystal.zh) and found(errors,Vector2i.RIGHT,"高度") and found(errors,Vector2i(4,4),"fire_1")

func make_editor() -> Control:
	var scene: PackedScene = preload("res://tools/map_editor/editor.tscn")
	var editor: Control = scene.instantiate()
	var tree: SceneTree = Engine.get_main_loop()
	editor.set_anchors_preset(Control.PRESET_TOP_LEFT)
	editor.size = Vector2(1280,720)
	tree.root.add_child(editor)
	editor.new_map()
	return editor

func test_skirmish_facing() -> bool:
	var handle := FileAccess.create_temp(FileAccess.WRITE,"hex-facing","json")
	var path := handle.get_path_absolute()
	handle.close()
	var editor := make_editor()
	var m: Model = editor.model
	m.data.starts.reverse()
	editor.canvas.roster[0] = {"class_id":"class_04"}
	editor.canvas.roster[1] = {"class_id":"class_24"}
	var pos := Vector2i(10,4)
	m.stamp(Tool.UNIT,pos,{"side":1,"creature":"water_1"})
	# D-8: the first attacker is east of the target. Front/back/rear flank.
	for sample: Array in [[null,3,3],[0,0,5],[5,5,4],[-1],[6],[0.5]]:
		if sample[0] != null:
			m.data.units[0].facing = sample[0]
		assert(m.save(path)==OK)
		var board := Board.new()
		board.read(path)
		var formal := State.new()
		var valid := formal.setup_skirmish(board,1,"class_04","class_24",editor.canvas.Style.Pack.skirmish_adjustment)
		var trial: State = editor.canvas.play_state(m)
		if sample.size()==1:
			assert(not valid and not trial)
			assert(not Model.readable(m.data) or found(Validation.new().check(m),pos,"朝向"))
			continue
		assert(valid and trial and Snapshot.encode(formal)==Snapshot.encode(trial))
		for state: State in [formal,trial]:
			state.units[0].adjustment = 0 # D-8 damage examples use index 0.
			var target := state.units[2]
			assert(target.facing==sample[1])
			var hp := target.hp
			assert(Actions.attack(state,0,pos).ok and hp-target.hp==sample[2])
	editor.free()
	return true

func test_editor_canvas_and_playtest() -> bool:
	var editor := make_editor()
	var m: Model = editor.model
	var p := Vector2i(3,4)
	m.stamp(Tool.UNIT,p,{"side":0,"creature":"earth_1","facing":1})
	m.stamp(Tool.PAINT,Vector2i(4,2),"terrain_void")
	editor.refresh(true)
	editor.action("top")
	editor.action("rotate")
	var field: Control = editor.canvas
	var empty := Vector2i(4,2)
	var ok: bool = field.pick(field.at_screen(empty)) == empty
	editor.action("play")
	if editor.battle == null:
		editor.free()
		return false
	var state: Model.Board = editor.battle.state.board
	ok = ok and state.size == m.size() and state.tile(empty) == 11
	ok = ok and editor.battle.cpu == [false,true] and editor.battle.state.units[2].facing == 1
	editor.battle.state.units[2].facing = 3
	editor.battle.restart()
	ok = ok and editor.battle.state.units[2].facing == 1 and editor.battle.state.board.tile(empty) == 11
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	editor.get_viewport().push_input(escape,true)
	ok = ok and editor.battle == null and editor.ui.visible and m.dirty()
	editor.action("undo")
	ok = ok and m.board().tile(empty) == 0 and m.unit_at(p).facing == 1
	editor.free()
	return ok

# Objectives naming a unit, or a tile a resize cut off, neither crash the
# preview nor pass validation (#55).
func test_editor_objectives() -> bool:
	var editor := make_editor()
	var m: Model = editor.model
	var p := Vector2i(3,4)
	m.stamp(Tool.UNIT,p,{"side":1,"creature":"earth_1","facing":1,"id":"gate"})
	m.data.objectives = {"win":[{"type":"unit_dead","unit":"gate"}],"lose":[{"type":"reach","tiles":[[8,6]],"side":1}]}
	editor.refresh(true)
	var shown: bool = editor.canvas.state != null and Validation.new().check(m).is_empty()
	m.stamp(Tool.ERASE,p,null)
	m.properties({"width":6,"height":5})
	editor.refresh(true)
	var still: bool = editor.canvas.state != null
	var errors := Validation.new().check(m)
	editor.free()
	return shown and still and errors.any(func(e: Dictionary) -> bool: return "勝敗條件" in e.message)

# A third-party id clashing with a placement is reported once, on the member.
func test_editor_member_ids() -> bool:
	var m := Model.new()
	m.stamp(Tool.UNIT,Vector2i(3,4),{"side":1,"creature":"earth_1","id":"gate"})
	m.data.third_parties = [{"allied_with":0,"units":[{"creature":"earth_1","x":2,"y":2,"id":"gate"}]}]
	var errors := Validation.new().check(m)
	var hits := errors.filter(func(e: Dictionary) -> bool: return "gate" in e.message)
	return hits.size() == 1 and hits[0].cell == Vector2i(2,2)

func test_save_requires_confirmation_and_keeps_extras() -> bool:
	var handle := FileAccess.create_temp(FileAccess.WRITE,"hex-confirm","json")
	var path := handle.get_path_absolute()
	handle.close()
	var editor := make_editor()
	var m: Model = editor.model
	m.data.extra = {"ratio":0.25}
	m.stamp(Tool.UNIT,Vector2i(3,3),{"side":1,"creature":"earth_1","facing":2})
	editor.save_map(path)
	var initial := FileAccess.get_file_as_bytes(path)
	m.stamp(Tool.LEVEL,Vector2i(1,4),9)
	editor.save_map(path)
	var dialog := editor.get_child(-1) as ConfirmationDialog
	var ok := not initial.is_empty() and FileAccess.get_file_as_bytes(path) == initial
	if not dialog or not dialog.visible:
		editor.free()
		return false
	editor.ui.report.get_child(1).pressed.emit()
	ok = ok and editor.canvas.error_cell == Vector2i(1,4)
	dialog.get_ok_button().pressed.emit()
	var copy := Model.new()
	ok = ok and copy.open(path) == OK and copy.data == m.data
	editor.free()
	return ok

func test_mirror_map() -> bool:
	var editor := make_editor()
	var m: Model = editor.model
	m.stamp(Tool.START,Vector2i(2,3),0)
	m.stamp(Tool.CRYSTAL,Vector2i(2,2))
	m.data.crystals[-1][2] = 0
	m.stamp(Tool.LEVEL,Vector2i(2,2),1)
	m.stamp(Tool.UNIT,Vector2i(6,2),{"side":0,"creature":"earth_1","facing":5})
	m.stamp(Tool.UNIT,Vector2i(8,1),{"side":1,"creature":"fire_1"})
	var original := m.data.duplicate(true)
	editor.ui.actions.mirror.pressed.emit()
	var dialog := editor.get_child(-1) as ConfirmationDialog
	assert(dialog and dialog.visible and m.data == original)
	dialog.get_ok_button().pressed.emit()
	assert(m.data.starts == [[2,3],[10,5]] and m.data.heights[6][10] == 1)
	assert(m.data.terrain[6][10] == "terrain_crystal1" and [10,6,1] in m.data.crystals)
	assert(m.data.crystals.size() == 3 and [6,4,-1] in m.data.crystals)
	assert(m.data.units.size() == 2 and m.data.units[1] == {"side":1,"creature":"earth_1","x":6,"y":6,"facing":2})
	assert(Validation.new().check(m).is_empty())
	m.undo()
	assert(m.data == original)
	m.stamp(Tool.START,Vector2i(6,4),0)
	assert(not m.mirror())
	m.properties({"width":12,"height":8})
	assert(m.mirror())
	var mirrored := m.unit_at(Vector2i(3,6))
	editor.free()
	return mirrored.side == 0 and not mirrored.has("facing") and m.data.starts[1] == [5,3]
