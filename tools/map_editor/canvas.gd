extends "res://game/battle/field.gd"

const Model = preload("model.gd")
const Campaign = preload("res://game/campaign.gd")

signal stroke_started
signal stroke_ended
signal stamped(p: Vector2i)
signal sampled(p: Vector2i)

var top_down := false
var painting := false
var last_stamp := Grid.NONE
var pick_board: Model.Board
var brush := 1
var error_cell := Grid.NONE
var roster := Style.Pack.records("creatures")

func _ready() -> void:
	super()
	locked = true
	depth_mode = 0
	mouse_default_cursor_shape = CURSOR_CROSS
	var ids: Array = Style.Pack.manifest.get("skirmish_masters",Campaign.masters.keys())
	for side: int in 2:
		roster[side] = Campaign.masters[ids[side]]
	resized.connect(frame_board)

func players() -> Array:
	var result := []
	for side: int in 2:
		result.append({"id":roster[side].class_id,"species":roster[side].creatures})
	return result

func play_state(model: Model) -> State:
	var battle := State.new()
	if not battle.setup(model.board(),1,players()):
		return null
	# Preplaced units are created in file order after the two masters.
	for i: int in battle.board.placements.size():
		var unit := battle.units[i+2]
		unit.facing = battle.board.placements[i].get("facing",unit.facing)
	return battle

func display(model: Model, reset_view: bool) -> void:
	var b := model.board()
	var s := State.new()
	# Preview even illegal placements so they can be repaired. Never mutate
	# document coordinates or let a bad start index into a terrain layer.
	for i: int in 2:
		b.starts[i] = b.starts[i].clamp(Vector2i.ZERO,b.size-Vector2i.ONE)
	for row: Array in b.heights:
		for x: int in row.size():
			row[x] = clampi(row[x],0,9)
	var placements := b.placements
	b.placements = []
	s.setup(b,1,players())
	for entry: Dictionary in placements:
		var p := Vector2i(entry.x,entry.y)
		if b.contains(p) and entry.side in [0,1] and Model.B.creatures.has(entry.creature):
			var u := s.create(entry.side,entry.creature,p)
			u.facing = clampi(entry.get("facing",u.facing),0,5)
	# Battle picking skips void. Only the picking proxy gives it a surface.
	pick_board = b.clone()
	pick_board.terrain = b.terrain.duplicate(true)
	for row: Array in pick_board.terrain:
		for x: int in row.size():
			if row[x] == 11:
				row[x] = 0
	var target := lens.target
	var zoom := lens.distance
	var sign_before := lens.sign_x
	var previous := hover
	load_board(s,roster,false)
	lens.sign_x = sign_before
	if reset_view:
		frame_board()
	else:
		lens.target = target
		lens.distance = zoom
		pose()
		if b.contains(previous):
			point(previous)
	for id: int in pieces:
		pieces[id].visible = not top_down

func frame_board() -> void:
	if not state or size.x < 2 or size.y < 2:
		return
	fit(true)
	# Include the top of tall columns in the overview.
	var peak := 0
	for row: Array in state.board.heights:
		peak = maxi(peak,row.max())
	lens.target.y = clampi(peak,0,9)*Grid.STEP*0.5
	lens.distance += lens.target.y*2
	if top_down:
		var half_span := maxf((lens.extent.x*0.5+1.5)*size.y/size.x,lens.extent.z*0.5+1.5)
		lens.distance = maxf(10,half_span/tan(deg_to_rad(lens.fov*0.5)) + lens.target.y)
	pose()

func pose() -> void:
	if top_down:
		lens.rotation_degrees = Vector3(-90,0 if lens.sign_x == 1 else 180,0)
		lens.target = lens.target.clamp(Vector3.ZERO,lens.extent + Vector3.UP*4)
		lens.position = lens.target + lens.basis.z*lens.distance
	else:
		lens.update_pose()
	queue_redraw()

func toggle_top() -> void:
	top_down = not top_down
	for id: int in pieces:
		pieces[id].visible = not top_down
	frame_board()

func rotate_view() -> void:
	rotate_board()
	pose()

func focus_cell(cell: Vector2i) -> void:
	error_cell = cell.clamp(Vector2i.ZERO,state.board.size-Vector2i.ONE)
	lens.target = Grid.center(state.board,error_cell)
	lens.distance = minf(lens.distance,26.0)
	lens.following = lens.target
	pose()

func pan_view(delta: Vector2) -> void:
	if top_down:
		var step := lens.sign_x*2.0*lens.distance*tan(deg_to_rad(lens.fov*0.5))/size.y
		lens.target += Vector3(delta.x,0,delta.y)*step
		pose()
	else:
		lens.pan(delta)
		queue_redraw()

func zoom_view(mouse: Vector2, closer: bool) -> void:
	var p := pick(mouse)
	var h := Grid.center(state.board,p).y if p != Grid.NONE else 0.0
	if top_down:
		var old_distance := lens.distance
		lens.distance = clampf(lens.distance*(0.87 if closer else 1.0/0.87),10,lens.fitted*1.25)
		pan_view((mouse-size*0.5)*(old_distance-lens.distance)/lens.distance)
	else:
		lens.zoom(mouse,closer,h)
	queue_redraw()

func pick(mouse: Vector2) -> Vector2i:
	var pixel := mouse*lens.ratio
	return Grid.pick(pick_board,tiles,lens.project_ray_origin(pixel),lens.project_ray_normal(pixel))

func _process(delta: float) -> void:
	if not land or not is_visible_in_tree():
		return
	super(delta)
	if not dragging and get_viewport().gui_get_hovered_control() == self:
		point(pick(get_local_mouse_position()))

func end_stroke() -> void:
	if painting:
		painting = false
		last_stamp = Grid.NONE
		stroke_ended.emit()

func stamp_at(p: Vector2i) -> void:
	if p == Grid.NONE or p == last_stamp:
		return
	if last_stamp != Grid.NONE:
		var distance := Hex.distance(last_stamp,p)
		for step: int in range(1,distance):
			stamped.emit(Hex.sample(last_stamp,p,step,distance))
	last_stamp = p
	stamped.emit(p)

func _gui_input(event: InputEvent) -> void:
	if not state:
		return
	if event is InputEventMouseMotion:
		if dragging:
			pan_view(-event.relative)
		elif painting:
			stamp_at(pick(event.position))
	elif event is InputEventMouseButton:
		var p := pick(event.position)
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					get_viewport().gui_release_focus()
					painting = true
					stroke_started.emit()
					stamp_at(p)
				else:
					end_stroke()
			MOUSE_BUTTON_RIGHT:
				if event.pressed and p != Grid.NONE:
					sampled.emit(p)
			MOUSE_BUTTON_MIDDLE:
				dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_view(event.position,event.button_index == MOUSE_BUTTON_WHEEL_UP)
		accept_event()

func outline(p: Vector2i, color: Color, width: float) -> void:
	var center := Grid.center(state.board,p)
	var points := PackedVector2Array()
	for i: int in 7:
		points.append(lens.screen(center+Terrain.corner(i)*0.97))
	draw_polyline(points,INK,width+1.8,true)
	draw_polyline(points,color,width,true)

func _draw() -> void:
	if not land:
		return
	for u: Unit in state.units:
		if u.master() or top_down:
			var c := at_screen(u.pos)
			var text: String = "P%d" % u.side if u.master() else roster[u.id].name.zh.left(2)
			if not top_down:
				c += Vector2(0,14)
			draw_circle(c,13,INK)
			draw_arc(c,12,0,TAU,32,Style.side(u.side),2,true)
			caption(c,text,Style.c("paper"),11)
	if error_cell != Grid.NONE:
		outline(error_cell,Style.c("low"),3)
	if hover != Grid.NONE:
		var r := brush-1
		for y: int in range(hover.y-r,hover.y+r+1):
			for x: int in range(hover.x-r,hover.x+r+1):
				var p := Vector2i(x,y)
				if state.board.contains(p) and Hex.distance(p,hover) <= r:
					outline(p,Color.WHITE if p == hover else GOLD,2 if p == hover else 1)
