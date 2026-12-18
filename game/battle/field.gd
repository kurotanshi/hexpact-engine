extends Control

const State = preload("res://core/battle_state.gd")
const Unit = preload("res://core/unit.gd")
const Hex = preload("res://core/hex.gd")
const Grid = preload("grid.gd")
const Terrain = preload("terrain.gd")
const Lens = preload("lens.gd")
const Visibility = preload("visibility.gd")
const Piece = preload("piece.gd")
const Style = preload("skin.gd")
const Scenery = preload("scenery.gd")
const Weather = preload("weather.gd")
const StageObject = preload("stage_object.gd")
const MapDecor = preload("map_decor.gd")
# The theme's scenery sets. A board names its set in board.scenery.
static var SETS: Dictionary = Style.Pack.scenery()
static var INK := Style.c("ink")
static var GOLD := Style.c("gold")
signal inspected(p: Vector2i)
var overlays: Array[Dictionary] = []
var friendly: Dictionary = {}
var losses: Dictionary = {}
var invalid: Array[Vector2i] = []
var summoning := false
var path: Array[Vector2i] = []
var ghost := Grid.NONE
var selected: int = -1
var order: Array[int] = []
var located: int = -1
var lang := "zh"
var face_tip := ""
var badge_tips: Array[Dictionary] = []
var target_tips: Array[Dictionary] = []
var facing: bool
var instant: bool:
	set(value):
		instant = value
		if land:
			land.instant = value
		settle_pieces()
# Scene detail from the settings: 0 off, 1 reduced, 2 full.
var decor := 2:
	set(value):
		decor = clampi(value,0,2)
		if backdrop:
			backdrop.decor = decor
		settle_pieces()
var locked: bool:
	set(value):
		locked = value
		if locked:
			point(Grid.NONE)
var elapsed: float
var marker_age: float
var camera_motion: Tween
var double_click: bool
signal pointed(p: Vector2i)
signal chosen(p: Vector2i)
var state: State
var tokens: Dictionary
var tiles: Array[Vector2i]
var active: Unit
var stops: Dictionary
var zoc_stops: Dictionary = {}
var targets: Dictionary
var reach: Dictionary
var area: Array[Vector2i]
var destination := Grid.NONE
var hover := Grid.NONE
var overlay_ui: Control
var preview: bool
var dragging: bool
var origin: Vector2
var moved: bool
var effects: Array[Dictionary]
var progress: float = 1.0
var shot_origin := Grid.NONE
var shot_target := Grid.NONE
var shot_arc: int
var view: SubViewport
var lens: Lens
var last_ray := Vector3.ZERO
var last_eye := Vector3.ZERO
var last_limit: float
var last_ground := Grid.NONE
var last_camera: Transform3D
var land: Terrain
var backdrop: Scenery
var weather: Weather
var decor_layer: MapDecor
var things: Array[StageObject] = []
var pieces: Dictionary[int,Piece]
var marks: ImmediateMesh
# Outlines of marks that a figure stands in front of (#93), or null when the
# theme draws marks over the figures.
var hidden_marks: ImmediateMesh
var pulses: Array[Vector2i]
var dirty: bool
var drawing_marks: bool
var focus_unit: int = -1
# Playback speed of CPU turns. Figures' frame clocks run this much faster too.
var rate := 1.0
# 0 off, 1 background only, 2 full depth of field.
var depth_mode := 1:
	set(value):
		depth_mode = value
		update_focus()

func _ready() -> void:
	clip_contents = true
	view = SubViewport.new()
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	lens = Lens.new()
	view.add_child(lens)
	lens.configure()
	var screen := TextureRect.new()
	screen.texture = view.get_texture()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.material = lens.post
	screen.mouse_filter = MOUSE_FILTER_IGNORE
	screen.show_behind_parent = true
	add_child(screen)
	screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Over the field and under the marks, badges and HUD.
	weather = Weather.new()
	add_child(weather)
	weather.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	marks = ImmediateMesh.new()
	var mat := Terrain.paint(Color(Color.WHITE,0.99),true)
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# #93: marks lie on the ground under the figures, unless the theme keeps
	# them on top. Figures use priorities up to 120.
	mat.render_priority = 121 if Style.marks_on_top else -2
	mat.no_depth_test = Style.marks_on_top
	add_overlay(marks,mat)
	if not Style.marks_on_top:
		hidden_marks = ImmediateMesh.new()
		var outline := ShaderMaterial.new()
		outline.shader = preload("hidden_marks.gdshader")
		outline.render_priority = 121
		add_overlay(hidden_marks,outline)
	mouse_exited.connect(leave_board)
	resized.connect(resize_view)
	get_window().size_changed.connect(resize_view)

func add_overlay(mesh: ImmediateMesh, mat: Material) -> void:
	var overlay := MeshInstance3D.new()
	overlay.layers = 2
	overlay.mesh = mesh
	overlay.material_override = mat
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(overlay)

func leave_board() -> void:
	# Keep the route and forecast while the player reads a HUD tooltip.
	if not locked and overlay_ui and overlay_ui._has_point(overlay_ui.get_local_mouse_position()):
		return
	point(Grid.NONE)

func load_board(s: State, names: Dictionary, showcase: bool) -> void:
	state = s
	tokens = names
	Style.use_parties(s.board.parties)
	tiles = Grid.cells(s.board)
	preview = showcase
	active = null
	focus_unit = -1
	effects.clear()
	shot_origin = Grid.NONE
	stops = {}
	zoc_stops.clear()
	targets = {}
	reach.clear()
	area.clear()
	destination = Grid.NONE
	hover = Grid.NONE
	dragging = false
	if not is_node_ready():
		return
	if land:
		land.free()
	if backdrop:
		backdrop.free()
	pieces.clear()
	selected = -1
	located = -1
	var look: Dictionary = SETS.sets.get(s.board.scenery,{})
	land = Terrain.new()
	land.instant = instant
	view.add_child(land)
	land.build(s.board,tiles,look)
	decor_layer = MapDecor.new()
	land.add_child(decor_layer)
	decor_layer.build(s.board)
	# Map objects marked for the battle stand as decoration and block nothing.
	things.clear()
	for entry: Dictionary in StageObject.read(s.board):
		if entry.get("battle",false):
			var thing := StageObject.new()
			thing.setup(s.board,entry,StageObject.facing_to(StageObject.cell(entry.at),StageObject.cell(entry.get("face"))))
			land.add_child(thing)
			things.append(thing)
	backdrop = Scenery.new()
	backdrop.decor = decor
	view.add_child(backdrop)
	backdrop.build(s.board,tiles,look)
	weather.show_kind(Weather.kind_of(s.board.weather,"map"))
	lens.night_light = look.get("night_light",[])
	backdrop.night = night_target()
	lens.sign_x = 1
	fit()
	refresh()
	backdrop.place(lens,lens.sign_x)

# Night lights in the vista: full at night, partly lit at dawn and dusk.
func night_target() -> float:
	return [0.45,0.0,1.0][clampi(state.period(),0,2)] if state else 0.0

func resize_view() -> void:
	if not view or not state or size.x <= 0 or size.y <= 0:
		return
	var native := size*get_viewport().get_stretch_transform().get_scale()
	view.size = Vector2i(native.round()).max(Vector2i(2,2))
	lens.ratio = Vector2(view.size)/size
	queue_redraw()

func fit(overview: bool = false) -> void:
	if not lens:
		return
	stop_camera()
	resize_view()
	lens.fit(state.board.size,size,preview or overview)
	if active and not overview:
		follow(active)

func stop_camera() -> void:
	if camera_motion:
		camera_motion.kill()

func follow(u: Unit, smooth: bool = false) -> void:
	focus_unit = u.serial
	if not lens:
		return
	stop_camera()
	var pos := Grid.center(state.board,u.pos)
	if smooth and not instant:
		camera_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		camera_motion.tween_method(center_camera,lens.target,pos,0.23)
	else:
		center_camera(pos)

func center_camera(pos: Vector3) -> void:
	lens.following = pos
	lens.target = pos
	lens.update_pose()
	update_focus()

# Called from _process and whenever the board or camera changes, so a
# capture tool that never runs _process still gets a focused picture.
func update_focus() -> void:
	if not lens or not lens.is_inside_tree() or not state:
		return
	var focus_at := lens.target
	var height := 0.0
	if pieces.has(focus_unit):
		var piece := pieces[focus_unit]
		focus_at = piece.position
		# Themes without grounding keep the original focus band.
		if piece.grounded:
			height = piece.focus_height()
	lens.focus(focus_at,depth_mode,height)

func settle_pieces() -> void:
	if not state:
		return
	for id: int in pieces:
		var piece := pieces[id]
		piece.calm = instant
		piece.decor = decor
		piece.settle(state.board.tile(state.units[id].pos))

# Shadow length, opacity and blur follow the sun, the moon or the fixed indoor light.
func shade_pieces() -> void:
	if Piece.grounding.is_empty():
		return
	var shade := Piece.shading(lens,state.period()==2)
	for piece: Piece in pieces.values():
		piece.lit(shade.direction,shade.length,shade.strength,shade.soften)

func rotate_board() -> void:
	lens.sign_x *= -1
	lens.update_pose()
	refresh()

func refresh_marks() -> void:
	for id: int in pieces:
		var u: Unit = state.units[id]
		var hovered := u.pos==hover or located==id
		pieces[id].mark(u,hovered or targets.has(u.pos),facing and active==u,active==u,
			located==id,hovered,selected==id,active!=null and not state.allied(u.side,active.side))
	dirty = true
	queue_redraw()

func refresh() -> void:
	if not land:
		return
	last_ray = Vector3.ZERO
	lens.light(state)
	land.sync(state.board)
	decor_layer.sync(state.board)
	backdrop.sync(state.board)
	for thing: StageObject in things:
		thing.turn_to(lens.sign_x)
	for u: Unit in state.units:
		if not u.alive():
			if pieces.has(u.serial) and not pieces[u.serial].fallen:
				pieces[u.serial].queue_free()
				pieces.erase(u.serial)
			continue
		if not pieces.has(u.serial):
			var piece := Piece.new()
			land.add_child(piece)
			var record: Dictionary = tokens[u.side if u.master() else u.id]
			piece.build(u,record.get("art_id",record.id),Style.side(u.side))
			pieces[u.serial] = piece
		var obj: Piece = pieces[u.serial]
		obj.position = Grid.center(state.board,u.pos)
		obj.face(u.facing,lens.sign_x)
	settle_pieces()
	shade_pieces()
	refresh_marks()
	sort_pieces()
	update_focus()
	queue_redraw()

func sort_pieces() -> void:
	var depths: Dictionary[int,float] = {}
	for id: int in pieces:
		depths[id] = pieces[id].sprite.global_position.z*lens.sign_x
	order = Visibility.front_first(depths)
	# Transparent passes draw back to front, then the inverted depth pass.
	for i: int in order.size():
		# Reserve the upper priorities for the occlusion pass, even on crowded maps.
		pieces[order[i]].body.render_priority = mini(119,4+order.size()-i)

func update_occlusion() -> void:
	var focused: Array[int] = []
	var bounds: Dictionary[int,Rect2] = {}
	var masks: Dictionary[int,BitMap] = {}
	var flips: Dictionary[int,bool] = {}
	for id: int in order:
		var obj := pieces[id]
		if obj.highlighted:
			focused.append(id)
		bounds[id] = obj.project(lens,obj.cover_rect())
		masks[id] = obj.cover_mask()
		flips[id] = obj.sprite.flip_h
	var faded := Visibility.occluders(order,bounds,focused,masks,flips)
	var figures: Array[Rect2] = []
	var depths: Array[float] = []
	for id: int in focused:
		figures.append(bounds[id])
		depths.append(-(pieces[id].sprite.global_position-lens.global_position).z*lens.sign_x)
	if backdrop:
		backdrop.occlude(lens,lens.sign_x,figures,depths)
	for id: int in order:
		pieces[id].faded = faded.has(id)

func pick(mouse: Vector2) -> Vector2i:
	if summoning and not targets.is_empty():
		for p: Vector2i in stops:
			if Geometry2D.is_point_in_polygon(mouse,summon_hex(p)):
				return p
	mouse *= lens.ratio
	var eye := lens.project_ray_origin(mouse)
	var ray := lens.project_ray_normal(mouse)
	var limit := INF
	var hit := Grid.NONE
	for id: int in order:
		var obj := pieces[id]
		if obj.fallen:
			continue
		var anchor := obj.sprite.global_position
		var distance := (anchor.z-eye.z)/ray.z
		if distance>0 and obj.covers(eye+ray*distance,lens.sign_x):
			limit = distance
			hit = state.units[id].pos
			break
	# Breathing can move a texel under a stationary pointer. Recheck masks
	# every frame, but only scan the terrain when the ray or its extent changes.
	if ray!=last_ray or eye!=last_eye or limit!=last_limit:
		last_ground = Grid.pick(state.board,tiles,eye,ray,limit)
		last_ray = ray
		last_eye = eye
		last_limit = limit
	return hit if last_ground==Grid.NONE else last_ground

func point(p: Vector2i) -> void:
	if p != hover:
		hover = p
		pointed.emit(p)
		refresh_marks()

func _process(delta: float) -> void:
	if not land or not is_visible_in_tree():
		return
	weather.still = instant
	if not instant and not preview:
		elapsed += delta
		marker_age += delta
		queue_redraw()
	for piece: Piece in pieces.values():
		piece.animate(0 if instant else delta*rate,progress)
		if piece.halo.visible:
			piece.halo.scale.x = 1+0.045*sin(elapsed*TAU/1.8)
			piece.halo.scale.z = piece.halo.scale.x
	if progress < 1:
		sort_pieces()
	if not preview and not dragging and not locked:
		var mouse: Vector2 = get_local_mouse_position()
		var v := Vector2(int(Input.is_key_pressed(KEY_RIGHT))-int(Input.is_key_pressed(KEY_LEFT)),
			int(Input.is_key_pressed(KEY_DOWN))-int(Input.is_key_pressed(KEY_UP)))
		if Rect2(Vector2.ZERO,size).has_point(mouse) and get_viewport().gui_get_hovered_control() == self:
			var edge: Vector2 = mouse.clamp(Vector2.ONE*12,size-Vector2.ONE*12)
			v += (mouse-edge)/12
			point(pick(mouse))
		if not v.is_zero_approx():
			stop_camera()
			lens.pan(v*delta*500)
			queue_redraw()
	if last_camera != lens.transform:
		last_camera = lens.transform
		backdrop.place(lens,lens.sign_x)
		queue_redraw()
	# Lights come on gradually as the clock turns to night.
	var night := night_target()
	backdrop.night = night if instant else move_toward(backdrop.night,night,delta*0.5)
	for piece: Piece in pieces.values():
		piece.set_lamp(backdrop.lamp_at(piece.global_position))
	update_occlusion()
	update_focus()
	# The summon tiles pulse.
	if summoning and not instant:
		dirty = true
	if dirty:
		draw_marks()
		dirty = false

func _gui_input(event: InputEvent) -> void:
	if preview or locked or state == null:
		return
	if event is InputEventMouseMotion and dragging:
		if origin.distance_to(event.position) > 5:
			moved = true
		if moved:
			stop_camera()
			lens.pan(-event.relative)
			queue_redraw()
	elif event is InputEventMouseButton:
		var m: Vector2 = event.position
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				double_click = event.double_click and event.button_index==MOUSE_BUTTON_LEFT and state.at(pick(m))!=null
				if double_click:
					inspected.emit(pick(m))
				dragging = true
				origin = m
				moved = false
			elif dragging:
				dragging = false
				if not moved and not double_click and event.button_index == MOUSE_BUTTON_LEFT:
					chosen.emit(pick(m))
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			stop_camera()
			var p := pick(m)
			lens.zoom(m,event.button_index == MOUSE_BUTTON_WHEEL_UP,Grid.center(state.board,p).y if p!=Grid.NONE else 0.0)
			queue_redraw()

func ring(p: Vector2i, color: Color, radius: float, width: float, fill: float = 0) -> void:
	if not drawing_marks:
		marks.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		if hidden_marks:
			hidden_marks.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		drawing_marks = true
	var c := Grid.center(state.board,p)+Vector3.UP*0.025
	for i: int in 6:
		var a := Terrain.corner(i)
		var b := Terrain.corner(i+1)
		var inner: float = radius-width
		marks.surface_set_color(color)
		if hidden_marks:
			hidden_marks.surface_set_color(color)
		for v: Vector3 in [a*inner,a*radius,b*radius,a*inner,b*radius,b*inner]:
			marks.surface_add_vertex(c+v)
			if hidden_marks:
				hidden_marks.surface_add_vertex(c+v)
		if fill > 0:
			marks.surface_set_color(Color(color,fill))
			marks.surface_add_vertex(c)
			marks.surface_add_vertex(c+a*inner)
			marks.surface_add_vertex(c+b*inner)

func stripe(p: Vector2i) -> void:
	var center := Grid.center(state.board,p)+Vector3.UP*0.032
	marks.surface_set_color(Style.c("attack"))
	for offset: float in [-0.32,0.0,0.32]:
		for v: Vector2 in [Vector2(-0.3,0),Vector2(0.3,0),Vector2(0.3,0.045),Vector2(-0.3,0),Vector2(0.3,0.045),Vector2(-0.3,0.045)]:
			marks.surface_add_vertex(center+Vector3(v.x,0,offset+v.x+v.y))

const OVERLAY_RADII := {"move":0.55,"attack":0.72,"magic":0.88,"spread":0.98,"threat":0.98}

func draw_marks() -> void:
	marks.clear_surfaces()
	if hidden_marks:
		hidden_marks.clear_surfaces()
	if preview:
		return
	for i: int in overlays.size():
		var layers: Dictionary = overlays[i]
		for key: String in layers:
			var radius: float = OVERLAY_RADII[key]
			var color := Style.c(key).lightened(i*0.12)
			for p: Vector2i in layers[key]:
				if key=="threat":
					ring(p,color,0.92,0.045,0.28)
					ring(p,Style.c("area").lightened(i*0.12),radius,0.045)
				else:
					ring(p,color,radius,0.058,0.2 if key=="move" else 0)
					if key=="attack":
						stripe(p)
	# Tiles a reach condition names (#55): gold to win, red to lose.
	for key: String in ["win","lose"]:
		for condition: Dictionary in state.board.objectives.get(key,[]):
			if condition.type=="reach":
				for tile: Array in condition.tiles:
					ring(Vector2i(tile[0],tile[1]),Style.c("accent" if key=="win" else "attack"),0.68,0.05,0.14)
	for p: Vector2i in reach:
		ring(p,Style.c("reach"),0.81,0.036)
	if not summoning:
		for p: Vector2i in stops:
			if zoc_stops.has(p):
				ring(p,Style.c("zoc"),0.94,0.07,0.22)
			else:
				ring(p,Style.c("move"),0.94,0.054,0.26)
		for p: Vector2i in targets:
			if not area.has(p):
				ring(p,Style.c("target"),0.94,0.065,0.32)
		for p: Vector2i in area:
			ring(p,Style.c("friendly" if friendly.has(p) else "area"),0.94,0.085,0.36)
	if destination != Grid.NONE and (not active or destination!=active.pos):
		ring(destination,Style.c("move"),1,0.08)
	if not summoning and hover != Grid.NONE and not state.at(hover):
		ring(hover,Style.c("paper"),1,0.085)
	for p: Vector2i in pulses:
		var phase: float = fmod(progress*2,1)
		ring(p,Color(Style.c("move")*3,1-phase),0.25+phase*0.74,0.11,0.38*(1-phase))
	if summoning:
		draw_summons()
	if drawing_marks:
		marks.surface_end()
		if hidden_marks:
			hidden_marks.surface_end()
		drawing_marks = false

func hop(t: float, id: int, a: Vector2i, b: Vector2i) -> void:
	var piece: Piece = pieces[id]
	piece.face(Hex.direction(a,b),lens.sign_x)
	piece.position = Grid.center(state.board,a).lerp(Grid.center(state.board,b),t)
	piece.settle(state.board.tile(a if t<0.5 else b))
	piece.step(t)
	sort_pieces()
	queue_redraw()

func play(s: State, events: Array, spell_area: Array[Vector2i]) -> void:
	state = s
	progress = 0
	for e: Dictionary in events:
		if e.type == "death" and pieces.has(e.unit):
			pieces[e.unit].fallen = true
			pieces[e.unit].position = Grid.center(s.board,s.units[e.unit].pos)
	refresh()
	for e: Dictionary in events:
		match e.type:
			"action":
				var obj: Piece = pieces[e.unit]
				var origin: Vector2i = s.units[e.unit].pos
				if e.target!=null and e.target!=origin:
					obj.face(Hex.direction(origin,e.target),lens.sign_x)
				obj.casting = e.kind in ["cast","summon"]
				if e.kind == "cast":
					pulses = spell_area
				elif e.kind == "attack":
					obj.recoil = obj.position.direction_to(Grid.center(s.board,e.target))*0.64
					if obj.ranged:
						shot_origin = origin
						shot_target = e.target
						shot_arc = s.units[e.unit].basic().arc
			"hp":
				if not pieces.has(e.unit):
					continue
				if e.delta < 0:
					pieces[e.unit].struck = true
				elif e.delta > 0 and not instant:
					pieces[e.unit].healed = true
			"summon":
				pieces[e.unit].summoned = true
				pieces[e.unit].particles()

func finish() -> void:
	effects.clear()
	shot_origin = Grid.NONE
	pulses = []
	progress = 1
	for obj: Piece in pieces.values():
		obj.fallen = false
		obj.struck = false
		obj.healed = false
		obj.summoned = false
		obj.casting = false
		obj.recoil = Vector3.ZERO
		obj.animate(0,1)
	refresh()

func caption(c: Vector2, value: String, tint: Color, px: int) -> void:
	var font: Font = Style.font("body")
	var pos: Vector2 = c+Vector2(-110,px*0.34)
	draw_string_outline(font,pos,value,HORIZONTAL_ALIGNMENT_CENTER,220,px,5,INK)
	draw_string(font,pos,value,HORIZONTAL_ALIGNMENT_CENTER,220,px,tint)

func at_screen(p: Vector2i) -> Vector2:
	return lens.screen(Grid.center(state.board,p))

func shot_position(t: float) -> Vector3:
	var start := Grid.center(state.board,shot_origin)
	var end := Grid.center(state.board,shot_target)
	# Follow the same parabolic height used for line of sight in Combat.reaches.
	var height := Grid.STEP*(2.0+shot_arc*t*(1.0-t))
	return start.lerp(end,t)+Vector3.UP*height

func draw_shot() -> void:
	var travel := inverse_lerp(0.10,Piece.IMPACT,progress)
	var head := lens.screen(shot_position(travel))
	var tail := lens.screen(shot_position(maxf(0,travel-0.13)))
	draw_line(tail,head,Color(Style.c("attack"),0.6),5,true)
	draw_line(tail,head,Style.c("core"),2,true)
	diamond(head,5,Style.c("attack"))
	diamond(head,3,Style.c("paper"))

static func board_roles(u: Unit) -> PackedStringArray:
	var found := PackedStringArray()
	if u.master():
		return found
	if u.basic().range>1:
		found.append("ranged")
	for id: String in u.skills:
		if not Unit.B.spells.has(id):
			continue
		var kind: int = Unit.B.spells[id].kind
		# Healing gets its own mark. Every other spell, ally status and water
		# level included, counts as casting.
		if kind==1 or kind==5:
			found.append("heal")
		elif not found.has("cast"):
			found.append("cast")
	return found

func role_glyph(center: Vector2, role: String) -> void:
	match role:
		"heal":
			draw_line(center+Vector2(-5,0),center+Vector2(5,0),INK,4,true)
			draw_line(center+Vector2(0,-5),center+Vector2(0,5),INK,4,true)
			draw_line(center+Vector2(-5,0),center+Vector2(5,0),Style.c("gain"),2,true)
			draw_line(center+Vector2(0,-5),center+Vector2(0,5),Style.c("gain"),2,true)
		"ranged":
			var tail := center+Vector2(-6,1)
			var head := center+Vector2(5,-2)
			draw_line(tail,head,INK,4,true)
			draw_line(tail,head,Style.c("attack"),2,true)
			draw_line(head,head+Vector2(-4,-3),Style.c("attack"),2,true)
			draw_line(head,head+Vector2(-3,4),Style.c("attack"),2,true)
		"cast":
			diamond(center,6,INK)
			diamond(center,4,Style.c("magic"))

func banner(tip: Vector2, height: float, side: int) -> void:
	var fly := PackedVector2Array([tip+Vector2(0,1),tip+Vector2(height*0.78,height*0.22),tip+Vector2(0,height*0.48)])
	draw_line(tip+Vector2(0,height),tip,INK,2,true)
	draw_colored_polygon(fly,Style.side(side))
	fly.append(fly[0])
	draw_polyline(fly,INK,1.5,true)

func draw_badges(u: Unit, pos: Vector2, top: Vector2, tile: float) -> void:
	if u.master():
		var mast := clampf(tile*0.42,16,30)
		var tip := top+Vector2(-mast*0.85,-mast*0.2)
		banner(tip,mast,u.side)
		badge_tips.append({"rect":Rect2(tip+Vector2(-4,-2),Vector2(mast,mast)),"hint":Style.terms.master[lang]})
	var badge := pos+Vector2(-8,2)
	var roles := board_roles(u)
	if tile<34 and hover!=u.pos:
		# At map scale the healer cross takes the element badge's place.
		if roles.has("heal"):
			role_glyph(badge,"heal")
		return
	var hint: String = Style.terms.elements[lang][u.element()]+"\n"+Style.terms.inspect_tip[lang]
	var glyph := badge+Vector2(-15,0)
	for role: String in roles:
		hint += "\n"+Style.terms.roles[lang][role]
		role_glyph(glyph,role)
		glyph.y -= 13
	badge_tips.append({"rect":Rect2(badge-Vector2.ONE*8,Vector2.ONE*16),"hint":hint})
	var key: String = Style.ELEMENTS[u.element()]
	if tile<52:
		diamond(badge,4,Style.c(key))
	else:
		draw_texture_rect(Style.icon(key),Rect2(badge-Vector2.ONE*7,Vector2.ONE*14),false)

func hp_segment(u: Unit, index: int) -> Color:
	var color := Style.side(u.side)
	if index>=u.hp-losses.get(u.serial,0):
		return color.lerp(Style.c("paper"),0.25+0.2*sin(elapsed*7))
	return color

func danger_outline(u: Unit) -> Color:
	if u.hp>3:
		return Color.TRANSPARENT
	return Color(Style.c("low"),0.45+0.55*absf(sin(elapsed*7)))

func diamond(c: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon([c+Vector2.UP*radius,c+Vector2.RIGHT*radius,c+Vector2.DOWN*radius,c+Vector2.LEFT*radius],color)

func draw_heal_motes(foot: Vector2, tile: float) -> void:
	# Stagger the motes within the same tween as the tint and floating number.
	var rise := inverse_lerp(Piece.HEAL_START,1.0,progress)
	for i: int in 5:
		var t := clampf((rise-i*0.05)/0.8,0.0,1.0)
		if t <= 0.0 or t >= 1.0:
			continue
		var x := (i*3%5-2)*0.16+0.06*sin(TAU*t+i)
		var pos := foot+Vector2(x,-0.1-t*1.1)*tile
		diamond(pos,2.5,Color(Style.c("gain"),sin(PI*t)))

func _get_tooltip(at_position: Vector2) -> String:
	if locked or preview or not state:
		return ""
	for region: Dictionary in target_tips:
		if region.rect.has_point(at_position):
			return region.hint
	for region: Dictionary in badge_tips:
		if region.rect.has_point(at_position):
			return region.hint
	return ""

func summon_hex(p: Vector2i) -> PackedVector2Array:
	var center := Grid.center(state.board,p)
	var points := PackedVector2Array()
	for i: int in 6:
		points.append(lens.screen(center+Terrain.corner(i)*0.92))
	return points

func summon_color(p: Vector2i) -> Color:
	if invalid.has(p):
		return Color(Style.c("b"),0.8)
	var pulse := 0.0 if instant else 0.07*sin(elapsed*TAU/1.8)
	return Color(Style.c("summon"),0.22+pulse)

# #93: summon tiles lie on the ground with the other marks, so the master and
# creatures beside them stay in front. Only the "×" stays on the canvas.
func draw_summons() -> void:
	for p: Vector2i in stops:
		var fill := summon_color(p)
		var chosen := hover==p and targets.has(p)
		ring(p,INK,0.94,0.13 if chosen else 0.1)
		ring(p,Style.c("paper") if chosen else Color(fill,1),0.92,0.09 if chosen else 0.06,fill.a)

func draw_summon_marks() -> void:
	for p: Vector2i in invalid:
		caption(at_screen(p),"×",summon_color(p),20)

func _draw() -> void:
	badge_tips.clear()
	if not land:
		return
	if ghost!=Grid.NONE and active and pieces.has(active.serial):
		var obj := pieces[active.serial]
		var sprite := obj.sprite
		var foot := at_screen(ghost)
		var px := lens.screen(Grid.center(state.board,ghost)+Vector3.RIGHT*sprite.pixel_size).distance_to(foot)
		var rect := obj.pixel_rect()
		var destination_rect := Rect2(foot+rect.position*px,rect.size*px)
		if sprite.flip_h:
			destination_rect.size.x *= -1
		var source := sprite.region_rect if sprite.region_enabled else Rect2(Vector2.ZERO,sprite.texture.get_size())
		draw_texture_rect_region(sprite.texture,destination_rect,source,Color(Color.WHITE,0.34))
	for i: int in range(1,path.size()):
		draw_dashed_line(at_screen(path[i-1]),at_screen(path[i]),Style.c("move"),3,6)
	for p: Vector2i in friendly:
		draw_arc(at_screen(p),22,0,TAU,32,Style.c("friendly"),3+sin(elapsed*9))
	for id: int in pieces:
		var u: Unit = state.units[id]
		if not u.alive():
			continue
		var base := pieces[id].position
		var c := lens.screen(base)
		var tile := absf(lens.screen(base+Vector3.RIGHT*Grid.HALF*2).x-c.x)
		if pieces[id].healed:
			draw_heal_motes(c,tile)
		var far_view := tile<34
		var width := 26.0 if far_view else clampf(tile*0.61,32,54)
		var pos := (c+Vector2(-width/2,tile*0.32*pieces[id].footprint)).round()
		var high := 4 if far_view else 5
		var bar := Rect2(pos,Vector2(width,high))
		draw_rect(bar.grow(1),INK)
		draw_rect(bar,Style.c("recess"))
		for i: int in u.hp:
			draw_rect(Rect2(pos+Vector2(i*width/10,0),Vector2(width/10-(0 if far_view else 1),high)),hp_segment(u,i))
		var danger := danger_outline(u)
		if danger.a>0:
			draw_rect(bar.grow(2),danger,false,2)
		if not far_view:
			draw_rect(Rect2(pos+Vector2(width/2-1.5,0),Vector2(2,high)),Style.c("brass"))
		var sprite := pieces[id].sprite
		var top := lens.screen(sprite.global_position+Vector3.UP*pieces[id].world_height())
		draw_badges(u,pos,top,tile)
		if active==u and not preview:
			var marker := Style.art("board_active_marker")
			var drop := 0.0 if instant else 14*pow(maxf(0,1-marker_age/0.18),2)
			var mid := top-Vector2(0,20+drop+4*sin(elapsed*TAU/1.8))
			var h := clampf(tile*0.34,18,28)
			badge_tips.append({"rect":Rect2(mid-Vector2.ONE*h/2,Vector2.ONE*h),"hint":Style.terms.active[lang]})
			if marker:
				draw_texture_rect(marker,Rect2(mid-Vector2(0.42,0.5)*h,Vector2(0.84,1)*h),false)
			else:
				diamond(mid,h*0.46,INK)
				diamond(mid,h*0.38,GOLD)
				diamond(mid,h*0.18,Style.c("core"))
			if facing:
				var compass := Style.art("board_facing_compass")
				badge_tips.append({"rect":Rect2(c-Vector2(0.6,0.4)*tile,Vector2(1.2,0.8)*tile),"hint":face_tip if face_tip else Style.terms.tips.face[lang]})
				if compass:
					draw_texture_rect(compass,Rect2(c-Vector2(0.6,0.4)*tile,Vector2(1.2,0.8)*tile),false,Color(Color.WHITE,0.58))
				else:
					for i: int in 6:
						var dir := Piece.direction(i)*lens.sign_x
						diamond(c+Vector2(dir.x*0.55,dir.z*0.36)*tile,4,Style.c("paper"))
		if u.remaining>0:
			var icon := Style.icon("status_"+Style.STATUS[u.flags&7])
			var d := clampf(tile*0.24,14,22)
			var loc := top+Vector2(width/2,8)
			badge_tips.append({"rect":Rect2(loc-Vector2.ONE*d/2,Vector2.ONE*d),"hint":Style.terms.status[lang][u.flags&7]+" "+Style.terms.minutes[lang]%u.remaining})
			if icon:
				draw_texture_rect(icon,Rect2(loc-Vector2.ONE*d/2,Vector2.ONE*d),false,Color(Color.WHITE,0.87+0.13*sin(elapsed*PI)))
			else:
				diamond(loc,8,Style.c(Style.STATUS[u.flags&7]))
			if hover==u.pos or tile>88:
				caption(loc+Vector2(0,20),Style.terms.minutes[lang]%u.remaining,Style.c("frost"),14)
	if summoning:
		draw_summon_marks()
	if shot_origin!=Grid.NONE and progress>=0.10 and progress<=Piece.IMPACT:
		draw_shot()
	if progress<Piece.IMPACT:
		return
	var rise := inverse_lerp(Piece.IMPACT,1.0,progress)
	for fx: Dictionary in effects:
		var c := lens.screen(Grid.center(state.board,fx.pos))
		var piece: Piece = pieces.get(fx.unit)
		var lift := 38.0*piece.footprint if piece else 38.0
		caption(c-Vector2(0,lift+rise*33+fx.row*26),fx.text,fx.color,23)
