extends VBoxContainer

const Model = preload("model.gd")
const Tool = Model.Tool
const Canvas = preload("canvas.gd")
const Style = Canvas.Style
const B = Model.B

signal requested(action: String)
signal edited(values: Dictionary)

var canvas := Canvas.new()
var document := Label.new()
var status := Label.new()
var notice := Label.new()
var report := VBoxContainer.new()
var actions := {}
var fields := {}
var palette := []
var tools := {}
var tool := Tool.PAINT
var tile := 0
var brush: OptionButton
var level: SpinBox
var creature: OptionButton
var side: OptionButton
var facing: OptionButton

func box(color: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin*0.6
	style.content_margin_bottom = margin*0.6
	return style

func design() -> Theme:
	var skin := Theme.new()
	skin.default_font = Style.font("body")
	skin.default_font_size = 14
	for type: String in ["Button","OptionButton"]:
		for key: String in ["normal","hover","pressed","hover_pressed","disabled"]:
			var color := "button"
			if "hover" in key:
				color = "hover"
			if "pressed" in key:
				color = "accent"
			if key == "disabled":
				color = "ink"
			skin.set_stylebox(key,type,box(Style.c(color),8))
			skin.set_color("font_"+key+"_color",type,Style.c("ink" if "pressed" in key else "paper"))
		skin.set_color("font_color",type,Style.c("paper"))
		skin.set_color("font_disabled_color",type,Style.c("muted"))
	skin.set_stylebox("normal","LineEdit",box(Style.c("recess"),7))
	skin.set_color("font_color","LineEdit",Style.c("paper"))
	skin.set_color("font_color","Label",Style.c("mist"))
	skin.set_constant("separation","VBoxContainer",6)
	skin.set_constant("separation","HBoxContainer",5)
	return skin

func expand(control: Control) -> void:
	control.size_flags_horizontal = SIZE_EXPAND_FILL

func panel(parent: Control, width := 0) -> Control:
	var panel_box := PanelContainer.new()
	panel_box.add_theme_stylebox_override("panel",box(Style.c("panel"),12))
	parent.add_child(panel_box)
	if width == 0:
		var row := HBoxContainer.new()
		panel_box.add_child(row)
		return row
	panel_box.custom_minimum_size.x = width
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel_box.add_child(scroll)
	var column := VBoxContainer.new()
	expand(column)
	scroll.add_child(column)
	return column

func row_in(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	return row

func label(parent: Control, text: String, heading := false) -> Label:
	var result := Label.new()
	result.text = text
	if heading:
		result.add_theme_color_override("font_color",Style.c("accent"))
		result.add_theme_font_size_override("font_size",16)
	parent.add_child(result)
	return result

func button(parent: Control, text: String, callback: Callable) -> Button:
	var result := Button.new()
	result.text = text
	result.pressed.connect(callback)
	result.focus_mode = FOCUS_CLICK
	result.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	parent.add_child(result)
	return result

func action(parent: Control, id: String, text: String, hint := "") -> Button:
	var result := button(parent,text,requested.emit.bind(id))
	result.tooltip_text = hint
	actions[id] = result
	return result

func options(parent: Control, titles: Array) -> OptionButton:
	var list := OptionButton.new()
	for text: String in titles:
		list.add_item(text)
	list.fit_to_longest_item = false
	expand(list)
	parent.add_child(list)
	return list

func _ready() -> void:
	theme = design()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bar := panel(self)
	label(bar,"地圖編輯器  ·  "+Style.Pack.id,true)
	bar.add_child(VSeparator.new())
	action(bar,"new","新增","Ctrl+N")
	action(bar,"open","開啟","Ctrl+O")
	action(bar,"save","儲存","Ctrl+S")
	action(bar,"as","另存新檔","Ctrl+Shift+S")
	bar.add_child(VSeparator.new())
	action(bar,"undo","復原","Ctrl+Z")
	action(bar,"redo","重做","Ctrl+Shift+Z")
	bar.add_child(document)
	expand(document)
	document.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	document.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action(bar,"fit","全圖  F")
	action(bar,"rotate","旋轉  R")
	action(bar,"top","俯視  T").toggle_mode = true
	action(bar,"validate","驗證")
	var play := action(bar,"play","▶  試玩","Esc 返回編輯器")
	play.add_theme_stylebox_override("normal",box(Style.c("accent"),10))
	play.add_theme_color_override("font_color",Style.c("ink"))
	var body := row_in(self)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	build_tools(panel(body,260))
	expand(canvas)
	canvas.custom_minimum_size = Vector2(240,220)
	body.add_child(canvas)
	build_properties(panel(body,244))
	var footer := panel(self)
	footer.add_child(status)
	expand(status)
	status.clip_text = true
	footer.add_child(notice)
	notice.add_theme_color_override("font_color",Style.c("accent"))
	label(footer,"  右鍵取樣   ·   中鍵平移   ·   滾輪縮放")
	choose_tile(0)

func tool_button(parent: Control, title: String, id: Tool) -> void:
	var b := button(parent,title,choose.bind(id))
	b.toggle_mode = true
	expand(b)
	tools[id] = b

func terrain_name(id: int) -> String:
	var title: String = Style.terms.terrain.zh[id]
	return title if not title.is_empty() else Style.terms.crystal.zh + str(id-11)

func build_tools(parent: Control) -> void:
	var sizes := row_in(parent)
	label(sizes,"筆刷大小",true)
	brush = options(sizes,["1  ·  單格","2  ·  7 格","3  ·  19 格"])
	brush.item_selected.connect(func(_i: int) -> void: choose(tool))
	var paint := row_in(parent)
	tool_button(paint,"繪製地形",Tool.PAINT)
	tool_button(paint,"填滿",Tool.FILL)
	var grid := GridContainer.new()
	grid.columns = 3
	parent.add_child(grid)
	for i: int in B.terrain.size():
		var b := button(grid,terrain_name(i),choose_tile.bind(i))
		var swatch := Image.create_empty(13,13,false,Image.FORMAT_RGBA8)
		swatch.fill(Color(Color(Style.config.tiles[i]),1))
		b.icon = ImageTexture.create_from_image(swatch)
		b.add_theme_font_size_override("font_size",13)
		b.tooltip_text = B.terrain[i].id
		b.toggle_mode = true
		expand(b)
		palette.append(b)
	parent.add_child(HSeparator.new())
	var height_row := row_in(parent)
	label(height_row,"高度",true)
	tool_button(height_row,"升高 +",Tool.RAISE)
	tool_button(height_row,"降低 −",Tool.LOWER)
	var exact := row_in(parent)
	tool_button(exact,"指定高度",Tool.LEVEL)
	level = SpinBox.new()
	level.max_value = 9
	exact.add_child(level)
	level.value_changed.connect(func(_n: float) -> void: choose(Tool.LEVEL))
	parent.add_child(HSeparator.new())
	var deployment := row_in(parent)
	tool_button(deployment,"切換"+Style.terms.crystal.zh,Tool.CRYSTAL)
	tool_button(deployment,"設定起點",Tool.START)
	var team := row_in(parent)
	label(team,"陣營")
	side = options(team,["0  我方","1  敵方"])
	side.custom_minimum_size.x = 90
	facing = options(team,Style.terms.direction.zh)
	facing.select(3)
	facing.tooltip_text = "預置單位朝向（試玩與正式戰鬥）"
	var creatures := []
	for id: String in B.creatures:
		var title: String = canvas.roster[id].name.zh
		creatures.append(id if title == id else title+"  ·  "+id)
	creature = options(parent,creatures)
	creature.item_selected.connect(func(_i: int) -> void: choose(Tool.UNIT))
	var units := row_in(parent)
	tool_button(units,"放置單位",Tool.UNIT)
	tool_button(units,"移除單位",Tool.ERASE)
	action(parent,"mirror","180° 點對稱鏡像","將陣營 0 起點所在的半張地圖複製到另一半")

func choose_tile(i: int) -> void:
	tile = i
	for j: int in palette.size():
		palette[j].set_pressed_no_signal(i == j)
	choose(Tool.FILL if tool == Tool.FILL else Tool.PAINT)

func choose(id: Tool) -> void:
	tool = id
	for key: int in tools:
		tools[key].set_pressed_no_signal(key == id)
	brush.disabled = id in [Tool.FILL,Tool.START,Tool.UNIT]
	canvas.brush = 1 if brush.disabled else brush.selected+1
	canvas.queue_redraw()

func value() -> Variant:
	match tool:
		Tool.LEVEL: return int(level.value)
		Tool.START: return side.selected
		Tool.UNIT: return {"side":side.selected,"creature":B.creatures.keys()[creature.selected],"facing":facing.selected}
	return B.terrain[tile].id

func sample(model: Model, p: Vector2i) -> void:
	var original := tool
	choose_tile(B.tiles[model.data.terrain[p.y][p.x]])
	level.set_value_no_signal(model.data.heights[p.y][p.x])
	var u := model.unit_at(p)
	if original in [Tool.RAISE,Tool.LOWER,Tool.LEVEL]:
		choose(Tool.LEVEL)
	elif original == Tool.START and [p.x,p.y] in model.data.starts:
		side.select(model.data.starts.find([p.x,p.y]))
		choose(Tool.START)
	elif not u.is_empty() and B.creatures.has(u.creature) and u.side in [0,1]:
		side.select(u.side)
		creature.select(B.creatures.keys().find(u.creature))
		facing.select(clampi(u.get("facing",Model.Hex.direction(p,Model.point(model.data.starts[1-u.side]))),0,5))
		choose(Tool.UNIT)

func property_input(parent: Control, title: String, key: String) -> void:
	var row := row_in(parent)
	label(row,title).custom_minimum_size.x = 62
	var input := LineEdit.new()
	expand(input)
	row.add_child(input)
	input.text_submitted.connect(func(_s: String) -> void: input.release_focus())
	input.focus_exited.connect(func() -> void:
		var value_in: Variant = input.text
		if key in ["width","height","day_cycle_hours"] and input.text.is_valid_int():
			value_in = input.text.to_int()
		edited.emit({key:value_in}))
	fields[key] = input

func build_properties(parent: Control) -> void:
	label(parent,"地圖屬性",true)
	property_input(parent,"中文名稱","name_zh")
	property_input(parent,"英文名稱","name_en")
	var lighting := row_in(parent)
	label(lighting,"光照").custom_minimum_size.x = 62
	var light := options(lighting,["戶外","室內明亮","室內微暗","室內黑暗"])
	light.item_selected.connect(func(i: int) -> void: edited.emit({"lighting":Model.LIGHTS[i]}))
	fields.lighting = light
	property_input(parent,"開始時間","start_time")
	property_input(parent,"週期 / 時","day_cycle_hours")
	parent.add_child(HSeparator.new())
	label(parent,"尺寸   ·   1–32 格",true)
	property_input(parent,"寬度","width")
	property_input(parent,"高度","height")
	label(parent,"縮小會裁切邊界外的單位與地形").add_theme_font_size_override("font_size",12)
	parent.add_child(HSeparator.new())
	label(parent,"驗證結果",true)
	parent.add_child(report)

func sync(model: Model) -> void:
	for key: String in fields:
		if key == "lighting":
			fields[key].select(Model.LIGHTS.find(model.data.lighting))
		else:
			fields[key].text = str(model.data[key])
	document.text = ("●  " if model.dirty() else "") + (model.path.get_file() if model.path else "未命名")
	document.tooltip_text = model.path
	actions.undo.disabled = model.past.is_empty()
	actions.redo.disabled = model.future.is_empty()

func results(errors: Array, checked: bool) -> void:
	for child: Node in report.get_children():
		child.free()
	canvas.error_cell = Canvas.Grid.NONE
	if not checked:
		label(report,"尚未驗證")
	elif errors.is_empty():
		label(report,"通過所有檢查")
	else:
		label(report,"%d 項問題" % errors.size()).add_theme_color_override("font_color",Style.c("low"))
		for error: Dictionary in errors:
			var cell: Vector2i = error.cell
			var title: String = error.message
			if cell != Canvas.Grid.NONE:
				title = "%s  %s" % [cell,title]
			var item := button(report,title,canvas.focus_cell.bind(cell))
			item.alignment = HORIZONTAL_ALIGNMENT_LEFT
			item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			item.disabled = cell == Canvas.Grid.NONE
