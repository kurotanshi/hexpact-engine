extends Control

const Model = preload("model.gd")
const Panels = preload("panels.gd")
const Validation = preload("validation.gd")
const BattleScene = preload("res://game/battle/battle.tscn")
const Battle = preload("res://game/battle/battle.gd")
const Grid = Battle.Grid

var model := Model.new()
var ui := Panels.new()
var canvas := ui.canvas
var battle: Battle
var pending_render := false
var previous_quit := true

# A child receives input before Battle handles Escape as a battle command.
class ExitPlaytest extends Node:
	signal leave
	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			leave.emit()

func _ready() -> void:
	previous_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	var background := ColorRect.new()
	background.color = Panels.Style.c("recess")
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(ui)
	ui.requested.connect(action)
	ui.edited.connect(edit_properties)
	canvas.stroke_started.connect(func() -> void: model.begin())
	canvas.stamped.connect(stamp)
	canvas.stroke_ended.connect(end_stroke)
	canvas.sampled.connect(func(p: Vector2i) -> void: ui.sample(model,p))
	canvas.pointed.connect(status)
	get_window().focus_exited.connect(canvas.end_stroke)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			open_map(arg.trim_prefix("--map="))
			return
	refresh(true)

func _exit_tree() -> void:
	get_tree().auto_accept_quit = previous_quit

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		discard(get_tree().quit)

func _process(delta: float) -> void:
	if battle:
		return
	if pending_render:
		render(false)
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var direction := Input.get_vector("ui_left","ui_right","ui_up","ui_down")
	if direction != Vector2.ZERO and canvas.state:
		canvas.pan_view(direction*delta*500)

func _input(event: InputEvent) -> void:
	if battle or not event is InputEventKey or not event.pressed or event.echo:
		return
	var id := ""
	if event.ctrl_pressed or event.meta_pressed:
		match event.keycode:
			KEY_Z: id = "redo" if event.shift_pressed else "undo"
			KEY_S: id = "as" if event.shift_pressed else "save"
			KEY_O: id = "open"
			KEY_N: id = "new"
	elif not get_viewport().gui_get_focus_owner() is LineEdit:
		match event.keycode:
			KEY_R: id = "rotate"
			KEY_T: id = "top"
			KEY_F: id = "fit"
	if id:
		get_viewport().set_input_as_handled()
		action(id)

func action(id: String) -> void:
	get_viewport().gui_release_focus()
	canvas.end_stroke()
	match id:
		"new": discard(new_map)
		"open": discard(file_dialog.bind(false))
		"save","as":
			if id == "as" or model.path.is_empty():
				file_dialog(true)
			else:
				save_map(model.path)
		"undo","redo":
			var dim := model.size()
			if id == "undo":
				model.undo()
			else:
				model.redo()
			refresh(dim != model.size())
		"mirror":
			var prompt := "以陣營 0 起點所在的左半或右半為準，覆寫另一半？\n中央欄上半歸左，下半歸右。中心格不變。"
			if model.size().y%2:
				prompt += "\n奇數列地圖只能依格號翻轉，鄰接關係可能改變。幾何對稱請使用偶數列。"
			confirm(prompt,"鏡像",mirror_map)
		"validate": validate()
		"play": playtest()
		"fit": canvas.frame_board()
		"rotate": canvas.rotate_view()
		"top":
			canvas.toggle_top()
			ui.actions.top.set_pressed_no_signal(canvas.top_down)

func mirror_map() -> void:
	if model.mirror():
		refresh(false)
	else:
		ui.notice.text = "請先將陣營 0 起點放在地圖內、中心格以外的位置"

func new_map() -> void:
	model = Model.new()
	refresh(true)

func confirm(message: String, ok: String, callback: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "地圖編輯器"
	dialog.dialog_text = message
	dialog.ok_button_text = ok
	dialog.cancel_button_text = "取消"
	dialog.confirmed.connect(callback)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()

func discard(callback: Callable) -> void:
	get_viewport().gui_release_focus()
	canvas.end_stroke()
	if model.dirty():
		confirm("捨棄尚未儲存的地圖變更？","捨棄",callback)
	else:
		callback.call()

func file_dialog(writing: bool) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if writing else FileDialog.FILE_MODE_OPEN_FILE
	dialog.title = "另存地圖" if writing else "開啟地圖"
	dialog.add_filter("*.json","JSON 地圖")
	var folder := Panels.Style.Pack.path(Panels.Style.Pack.id,"maps")
	if model.path:
		folder = model.path.get_base_dir()
	dialog.current_dir = ProjectSettings.globalize_path(folder)
	if writing:
		dialog.current_file = model.path.get_file() if model.path else "new_map.json"
	dialog.file_selected.connect(save_map if writing else open_map)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered_ratio(0.72)

func open_map(file: String) -> void:
	var result := model.open(file)
	if result == OK:
		refresh(true)
	else:
		if not canvas.state:
			refresh(true)
		ui.notice.text = "無法開啟 %s · %s" % [file.get_file(),error_string(result)]

func save_map(file: String) -> void:
	var count := validate()
	if count:
		confirm("地圖有 %d 項問題。仍要儲存 %s？" % [count,file.get_file()],"仍要儲存",write_map.bind(file))
	else:
		write_map(file)

func write_map(file: String) -> void:
	var result := model.save(file)
	ui.sync(model)
	ui.notice.text = "已儲存 "+file.get_file() if result == OK else "儲存失敗 · "+error_string(result)

func validate() -> int:
	var errors := Validation.new().check(model)
	ui.results(errors,true)
	ui.notice.text = "驗證通過" if errors.is_empty() else "驗證發現 %d 項問題" % errors.size()
	return errors.size()

func edit_properties(values: Dictionary) -> void:
	var dim := model.size()
	for key: String in ["width","height","day_cycle_hours"]:
		if not values.has(key):
			continue
		if not values[key] is int or values[key] < 1 or (key != "day_cycle_hours" and values[key] > 32):
			ui.sync(model)
			ui.notice.text = "週期須為正整數" if key == "day_cycle_hours" else "尺寸須為 1–32 格"
			return
	model.properties(values)
	refresh(model.size() != dim)

func stamp(p: Vector2i) -> void:
	if not model.contains(p):
		return
	model.stamp(ui.tool,p,ui.value(),canvas.brush)
	pending_render = true

func end_stroke() -> void:
	model.finish()
	ui.sync(model)
	ui.results([],false)
	ui.notice.text = ""

func refresh(reset_view: bool) -> void:
	ui.sync(model)
	ui.results([],false)
	ui.notice.text = ""
	render(reset_view)

func render(reset_view: bool) -> void:
	pending_render = false
	canvas.display(model,reset_view)
	status(canvas.hover)

func status(p: Vector2i) -> void:
	if not model.contains(p):
		ui.status.text = "%d × %d   ·   %s" % [model.data.width,model.data.height,model.data.name_zh]
		return
	var tile: int = Model.B.tiles[model.data.terrain[p.y][p.x]]
	ui.status.text = "X %02d    Y %02d    高度 %d    ·    %s" % [p.x,p.y,model.data.heights[p.y][p.x],ui.terrain_name(tile)]
	var unit := model.unit_at(p)
	if unit:
		ui.status.text += "    ·    陣營 %d  %s" % [unit.side,unit.creature]

func playtest() -> void:
	if validate() != 0:
		return
	var state := canvas.play_state(model)
	if not state:
		ui.notice.text = "無法建立試玩戰局"
		return
	ui.hide()
	canvas.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	battle = BattleScene.instantiate()
	battle.cpu = [false,true]
	var snapshot := Battle.Snapshot.encode(state)
	battle.resume_data = snapshot
	battle.menu_requested.connect(return_to_map)
	var escape := ExitPlaytest.new()
	escape.leave.connect(return_to_map)
	battle.add_child(escape)
	add_child(battle)
	# Battle consumes the snapshot in _ready. Rematch must use this board too.
	battle.resume_data = snapshot

func return_to_map() -> void:
	battle.process_mode = PROCESS_MODE_DISABLED
	battle.queue_free()
	battle = null
	canvas.view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	ui.show()
