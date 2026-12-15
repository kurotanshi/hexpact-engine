extends "capture_window.gd"

const Battle = preload("res://game/battle/battle.gd")
var scene: Battle

func _initialize() -> void:
	run.call_deferred()

func capture(label: String) -> void:
	if scene.field.view.size!=requested or scene.field.size!=Vector2(requested):
		push_error("Field does not cover the window")
		failed = true
	var path := "ui_battle_"+label.trim_prefix("ui_") if label.begins_with("ui_") else "hd2d_battle_"+label
	await capture_path(path)
	if OS.get_cmdline_user_args().has("c4h"):
		check_column(label)

func run() -> void:
	if not prepare_window():
		return

	root.unresizable = true
	check_camera_corners()
	scene = load("res://game/battle/battle.tscn").instantiate()
	root.add_child(scene)
	if OS.get_cmdline_user_args().has("c4h"):
		scene.hud.instant = true
		scene.field.instant = true
		var base := suffix
		for lang: String in ["zh","en"]:
			for compact: bool in [false,true]:
				suffix = base+"_"+lang+("_compact" if compact else "_normal")
				scene.lang = lang
				scene.compact = compact
				await capture_column()
		quit(1 if failed else 0)
		return
	scene.choose_map(1)
	if OS.get_cmdline_user_args().has("c4e"):
		await capture_occlusion()
		await benchmark()
		quit(1 if failed else 0)
		return
	if OS.get_cmdline_user_args().has("c4d"):
		await capture_pickers()
		quit(1 if failed else 0)
		return
	scene.state.clock = 720
	scene.begin()
	scene.field.locked = true
	while scene.phase != Battle.Phase.MOVE:
		await process_frame
	for i: int in 24:
		await process_frame
	var lens := scene.field.lens
	if not lens.screen(lens.target).is_equal_approx(lens.safe.get_center()) or lens.footprint().size()!=5:
		push_error("Incorrect camera focus or minimap footprint")
		failed = true
	if scene.field.pick(scene.field.at_screen(scene.actor.pos))!=scene.actor.pos:
		push_error("Incorrect actor picking")
		failed = true
	await capture("day")
	await capture("ui_default")
	scene.analyze(Battle.A.INFO,scene.actor.serial)
	scene.field.locked = true
	await create_timer(0.3).timeout
	await capture("ui_detail")
	scene.back()
	scene.analyze(Battle.A.THREAT,scene.actor.serial)
	scene.field.locked = true
	await create_timer(0.3).timeout
	await capture("ui_threat")
	scene.clear_analysis()
	scene.state.clock = 1320
	scene.field.refresh()
	scene.layout()
	for i: int in 12:
		await process_frame
	await capture("night")
	scene.select_cell(scene.actor.pos)
	scene.change(Battle.Phase.SPELL)
	scene.choose("cast","spell_rise")
	if scene.phase != Battle.Phase.FACE:
		push_error("Unable to cast")
		quit(1)
		return
	scene.commit_action(scene.actor.facing)
	while scene.field.progress < 0.28:
		await process_frame
	if scene.field.pulses.is_empty():
		push_error("No spell area")
		quit(1)
		return
	await capture("spell")
	while scene.phase == Battle.Phase.PLAY:
		await process_frame
	await capture_pickers()
	await capture_occlusion()
	await benchmark()
	quit(1 if failed else 0)

func check_camera_corners() -> void:
	const Lens = preload("../game/battle/lens.gd")
	var view := SubViewport.new()
	view.size = Vector2i(1280,720)
	root.add_child(view)
	var lens := Lens.new()
	view.add_child(lens)
	lens.configure()
	lens.safe = Rect2(8,80,912,544)
	lens.fit(Vector2i(32,32),Vector2(view.size))
	for corner: Vector3 in [Vector3.ZERO,lens.extent,Vector3(lens.extent.x,0,0),Vector3(0,0,lens.extent.z)]:
		lens.following = corner
		lens.target = corner
		for direction: int in [1,-1]:
			lens.sign_x = direction
			lens.update_pose()
			if not lens.safe.has_point(lens.screen(corner)):
				push_error("Focused corner outside field")
				failed = true
		lens.pan(Vector2(5000,-5000))
		for closer: bool in [true,false]:
			lens.zoom(lens.safe.get_center(),closer)
			for p: Vector2 in lens.footprint():
				# The lens may pan a tile past the sides and the top HUD strip (in pixels) past the far edge.
				# ponytail: fixed world allowance; derive it from Lens if the HUD grows.
				if not Rect2(0,0,lens.extent.x,lens.extent.z).grow_individual(4,10,4,10).has_point(p):
					push_error("Camera outside board")
					failed = true
	view.free()

func check_column(label: String) -> void:
	var hud := scene.hud
	var x := hud.size.x-352
	var safe := scene.field.lens.safe
	if not safe.is_equal_approx(Rect2(Vector2(8,80)*hud.scale,scene.size-Vector2(368,176)*hud.scale)):
		push_error(label+" unexpected camera bounds: "+str(safe))
		failed = true
	var buttons: Array[Rect2] = []
	var map_buttons := 0
	for item: Dictionary in hud.zones:
		var r: Rect2 = item.rect
		if r.position.x<x:
			continue
		if r.end.x>hud.size.x-7.99 or r.position.y<8 or r.end.y>hud.size.y-8:
			push_error(label+" outside column: "+str(r))
			failed = true
		if not item.callback.is_valid():
			continue
		if r.position.y==hud.map_box.end.y+8 and not item.hint.is_empty():
			map_buttons += 1
		for other: Rect2 in buttons:
			if r.grow(7.9).intersects(other):
				push_error(label+" buttons too close: "+str([other,r]))
				failed = true
		buttons.append(r)
	if map_buttons!=4:
		push_error(label+" missing minimap controls")
		failed = true
	for side: int in 2:
		var y := 244+hud.column_gap()+side*58
		var gauge := hud.get_tooltip(Vector2(x+80,y))
		if gauge.is_empty() or gauge!=hud.get_tooltip(Vector2(x+324,y)):
			push_error(label+" inconsistent MP tooltips")
			failed = true

func capture_column() -> void:
	scene.choose_map(1)
	scene.state.clock = 720
	scene.state.units[0].wait = 0
	scene.state.units[1].wait = 100
	scene.begin()
	scene.field.locked = true
	await capture("ui_idle")
	for p: Vector2i in scene.commands:
		if p!=scene.actor.pos:
			scene.field.point(p)
			break
	await capture("ui_move")
	scene.field.point(Battle.Grid.NONE)
	scene.hud.menu_toggle()
	scene.field.locked = true
	await capture("ui_analysis")
	scene.back()
	scene.open_unit(scene.actor.pos)
	scene.field.locked = true
	await capture("ui_detail")
	scene.back()
	scene.select_cell(scene.actor.pos)
	scene.field.locked = true
	await capture("ui_command")
	scene.action(2)
	scene.field.locked = true
	await capture("ui_spell")
	await capture_pickers()

func benchmark() -> void:
	scene.choose_map(mini(3,Battle.MAPS.size()-1))
	for y: int in range(3,7):
		for x: int in range(2,7):
			var p := Vector2i(x,y)
			if not scene.state.at(p) and scene.state.units.size()<20:
				scene.state.create(y%2,"earth_3",p)
	for unit: Battle.Unit in scene.state.units:
		unit.wait = 100
	scene.state.units[0].wait = 0
	scene.begin()
	scene.field.locked = true
	scene.field.point(Vector2i(3,4))
	scene.select_cell(Vector2i(5,4))
	for i: int in 60:
		await process_frame
	var start: int = Time.get_ticks_usec()
	for i: int in 180:
		await process_frame
	if DisplayServer.get_name()!="headless":
		print(RenderingServer.get_current_rendering_method()," ",scene.state.board.size,
			" units ",scene.state.units.size()," FPS ",180e6/(Time.get_ticks_usec()-start))

func capture_pickers() -> void:
	scene.choose_map(1)
	scene.state.clock = 720
	var archer := scene.state.create(0,"earth_3",Vector2i(11,5))
	var target := Vector2i(9,4)
	scene.state.create(1,"water_1",target)
	scene.state.create(1,"fire_1",Vector2i(13,4))
	scene.state.create(1,"sky_1",Vector2i(10,7))
	scene.state.create(1,"earth_1",Vector2i(13,7))
	for unit: Battle.Unit in scene.state.units:
		unit.wait = 100
	scene.state.units[0].wait = 0
	scene.begin()
	scene.select_cell(scene.actor.pos)
	scene.action(3)
	scene.field.locked = true
	await create_timer(0.4).timeout
	if scene.phase!=Battle.Phase.SUMMON:
		failed = true
		return
	await capture("ui_summon")
	scene.back()
	scene.state.units[0].wait = 100
	archer.wait = 0
	scene.next_turn()
	scene.field.locked = true
	scene.field.point(target)
	await capture("ui_guardian")
	scene.select_cell(archer.pos)
	scene.choose("attack","")
	scene.field.locked = true
	scene.field.point(target)
	await create_timer(0.4).timeout
	if scene.phase!=Battle.Phase.TARGET or scene.options.size()<4 or not scene.favorable:
		failed = true
		push_error("Missing affinity targets")
		return
	await capture("ui_target")
	scene.select_cell(target)
	scene.field.locked = true
	await capture("ui_face")

func capture_occlusion() -> void:
	scene.choose_map(1)
	scene.state.clock = 720
	# Two rows away the silhouettes can miss under the HUD's off-center projection.
	var front := scene.state.create(0,"earth_6",Battle.Hex.neighbor(scene.state.units[0].pos,4))
	for unit: Battle.Unit in scene.state.units:
		unit.wait = 100
	scene.state.units[0].wait = 0
	scene.begin()
	scene.field.locked = true
	await create_timer(0.4).timeout
	if not scene.field.pieces[front.serial].faded:
		failed = true
		push_error("Expected foreground unit to fade")
	var field := scene.field
	var piece := field.pieces[front.serial]
	var sprite := piece.sprite
	var center := sprite.global_position+Vector3.UP*piece.idle_height*sprite.pixel_size*sprite.scale.y*0.5
	if field.pick(field.lens.screen(center))!=front.pos:
		failed = true
		push_error("Expected foreground sprite to win picking")
	await capture("ui_occlusion")
	field.rotate_board()
	await process_frame
	await process_frame
	if field.pieces[front.serial].faded:
		failed = true
		push_error("Rotating the camera should restore opacity")
