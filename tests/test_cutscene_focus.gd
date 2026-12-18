extends "fixture.gd"

# Cutscene depth of field keeps the whole cast sharp (#75).
const Cutscene = preload("../game/cutscene/cutscene.gd")
const Lens = preload("../game/battle/lens.gd")

func depth_of(lens: Lens, p: Vector3) -> float:
	return (lens.position-p).dot(lens.basis.z)

func test_lens_span_covers_every_point() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var lens := Lens.new()
	root.add_child(lens)
	lens.configure()
	lens.pixels = Vector2(320,180)
	lens.ratio = Vector2.ONE
	lens.position = Vector3(6,14,20)
	lens.look_at(Vector3(6,0,5))
	lens.target = Vector3(6,0,5)
	var near_point := Vector3(6,0,9)
	var far_point := Vector3(6,2,2)
	var area := lens.span([near_point,far_point])
	var depths: bool = is_equal_approx(area.x,depth_of(lens,near_point)) and is_equal_approx(area.y,depth_of(lens,far_point))
	var rows: bool = area.w>0.05 and area.z>0.0 and area.z<1.0
	var lone := lens.span([Vector3(6,0,5)])
	lens.hold(area)
	var applied: bool = lens.post.get_shader_parameter("blur")==not lens.desktop
	if lens.desktop:
		var optics: CameraAttributesPractical = lens.attributes
		applied = applied and optics.dof_blur_near_distance<area.x and optics.dof_blur_far_distance>area.y
	else:
		applied = applied and is_equal_approx(lens.post.get_shader_parameter("spread"),area.w)
	# A single focus point, as in battle, leaves no extra band.
	lens.focus(Vector3(6,0,5),2)
	var battle: bool = lens.desktop or is_zero_approx(lens.post.get_shader_parameter("spread"))
	# A point behind the camera falls back to the target.
	var behind := lens.span([Vector3(6,14,40)])
	lens.free()
	return depths and rows and is_zero_approx(lone.w) and applied and battle and behind.x==behind.y

func cast_scene(style: String) -> Cutscene:
	var scene := Cutscene.new()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	scene.focus_style = style
	scene.spawn("earth_1",Vector2i(1,0))
	scene.spawn("water_1",Vector2i(4,3))
	scene.spotlight = "water_1"
	return scene

func test_cast_keeps_everyone_sharp() -> bool:
	var scene := cast_scene("cast")
	scene.update_focus(0.016)
	var lens: Lens = scene.lens
	var near_piece: Vector3 = scene.actors.earth_1.piece.position
	var far_piece: Vector3 = scene.actors.water_1.piece.position
	var a := depth_of(lens,near_piece)
	var b := depth_of(lens,far_piece)
	var covered: bool = scene.focus_now.x<=minf(a,b)+0.01 and scene.focus_now.y>=maxf(a,b)-0.01
	scene.free()
	var speaker := cast_scene("speaker")
	speaker.update_focus(0.016)
	var only: float = depth_of(speaker.lens,speaker.actors.water_1.piece.position)
	var other: float = depth_of(speaker.lens,speaker.actors.earth_1.piece.position)
	var narrow: bool = speaker.focus_now.x>=minf(only,other)+0.01 or speaker.focus_now.y<=maxf(only,other)-0.01
	speaker.free()
	return covered and narrow

func test_focus_eases_and_can_be_off() -> bool:
	var scene := cast_scene("speaker")
	scene.instant = false
	scene.update_focus(0.016)
	var start: Vector4 = scene.focus_now
	scene.spotlight = "earth_1"
	var goal: Vector4 = scene.lens.span(scene.focus_points())
	scene.update_focus(0.05)
	var eased: bool = not scene.focus_now.is_equal_approx(goal) and not scene.focus_now.is_equal_approx(start)
	for i: int in 200:
		scene.update_focus(0.05)
	var arrived: bool = scene.focus_now.is_equal_approx(goal)
	scene.instant = true
	scene.spotlight = "water_1"
	scene.update_focus(0.016)
	var snapped: bool = scene.focus_now.is_equal_approx(scene.lens.span(scene.focus_points()))
	scene.focus_style = "off"
	scene.update_focus(0.016)
	var off: bool = scene.lens.post.get_shader_parameter("blur")==false
	scene.focus_style = "cast"
	scene.depth = false
	scene.update_focus(0.016)
	off = off and scene.lens.post.get_shader_parameter("blur")==false
	scene.free()
	return eased and arrived and snapped and off

func test_focus_style_values() -> bool:
	return Cutscene.focus_style_of(null)=="cast" and Cutscene.focus_style_of("speaker")=="speaker" \
		and Cutscene.focus_style_of("off")=="off" and Cutscene.focus_style_of("blurry")=="cast" and Cutscene.focus_style_of(2)=="cast"

# A script picks focus per shot (#80): off for a wide shot, on objects by their cells.
const SceneScript = preload("../game/cutscene/scene_script.gd")
const Grid = preload("../game/battle/grid.gd")
const IMAGE := "art/portraits/master_00.png"

func test_focus_beat_turns_blur_off_and_back() -> bool:
	var scene := cast_scene("cast")
	scene.instant = false
	scene.update_focus(0.016)
	scene.set_focus({"do":"focus","mode":"off","time":1.0})
	scene.update_focus(0.5)
	# Halfway through the blend the blur is still on, but wider.
	var blending: bool = scene.lens.post.get_shader_parameter("blur")==not scene.lens.desktop and scene.focus_now.w>0.2
	scene.update_focus(0.6)
	scene.update_focus(0.016)
	var off: bool = scene.focus_set==false and scene.lens.post.get_shader_parameter("blur")==false
	scene.set_focus({"do":"focus","mode":"cast","time":0.6})
	var from_open: bool = scene.focus_from.is_equal_approx(Cutscene.FOCUS_OPEN)
	for i: int in 20:
		scene.update_focus(0.05)
	var back: bool = scene.focus_now.is_equal_approx(scene.lens.span(scene.focus_points())) and scene.focus_time==0.0
	# Reduced motion switches at once.
	scene.instant = true
	scene.set_focus({"do":"focus","mode":"off","time":2.0})
	scene.update_focus(0.016)
	var at_once: bool = scene.lens.post.get_shader_parameter("blur")==false
	# The player's setting still wins.
	scene.set_focus({"do":"focus","mode":"cast","time":0})
	scene.depth = false
	scene.update_focus(0.016)
	var player: bool = scene.lens.post.get_shader_parameter("blur")==false
	scene.free()
	return blending and off and from_open and back and at_once and player

func test_focus_on_keeps_objects_sharp() -> bool:
	var scene := cast_scene("speaker")
	scene.place_thing({"do":"place","id":"train","image":IMAGE,"at":[1,3],"cells":2})
	scene.set_focus({"do":"focus","on":["train","earth_1"],"time":0})
	var points := scene.focus_points()
	var cells: bool = points.has(Grid.center(scene.board,Vector2i(1,3))) and points.has(Grid.center(scene.board,Vector2i(2,3)))
	var actor: bool = points.has(scene.actors.earth_1.piece.position)
	var speaker_left: bool = not points.has(scene.actors.water_1.piece.position)
	scene.update_focus(0.016)
	var area: Vector4 = scene.focus_now
	var depth := depth_of(scene.lens,Grid.center(scene.board,Vector2i(2,3)))
	var sharp: bool = area.x<=depth+0.01 and area.y>=depth-0.01
	# A mode alone drops the names.
	scene.set_focus({"do":"focus","mode":"cast","time":0})
	var cleared: bool = scene.focus_on.is_empty() and scene.focus_points().has(scene.actors.water_1.piece.position)
	scene.free()
	return cells and actor and speaker_left and sharp and cleared

func test_focus_on_falls_back_when_names_leave() -> bool:
	var scene := cast_scene("cast")
	scene.place_thing({"do":"place","id":"train","image":IMAGE,"at":[1,3],"cells":2})
	scene.set_focus({"do":"focus","on":["train"],"time":0})
	var named: bool = not scene.focus_points().has(scene.actors.water_1.piece.position)
	scene.remove_thing("train")
	# With every name gone the shot's mode decides again, not the camera target alone.
	var points := scene.focus_points()
	var cast: bool = points.has(scene.actors.water_1.piece.position) and points.has(scene.actors.earth_1.piece.position)
	scene.set_focus({"do":"focus","mode":"off","on":["train"],"time":0})
	scene.update_focus(0.016)
	var off: bool = scene.lens.post.get_shader_parameter("blur")==false
	scene.free()
	return named and cast and off

func test_focus_beat_checks() -> bool:
	var board := battle().board
	var lines: Array = []
	var good := SceneScript.check({"cast":{"hero":{"at":[0,1]}},"beats":[
		{"do":"place","id":"train","image":IMAGE,"at":[1,3],"cells":2},
		{"do":"focus","mode":"off"},{"do":"focus","mode":"speaker","time":0.6},
		{"do":"focus","on":["hero","train"]},{"do":"focus","mode":"cast","on":["train"],"time":0}]},lines,board,{})
	var bad := SceneScript.check({"cast":{"hero":{"at":[0,1]}},"beats":[
		{"do":"focus"},{"do":"focus","mode":"blurry"},{"do":"focus","on":[]},{"do":"focus","on":["nobody"]},
		{"do":"focus","mode":"off","on":["hero"]},{"do":"focus","mode":"cast","time":-1},{"do":"focus","on":"hero"}]},lines,board,{})
	return good.is_empty() and bad.size()==7
