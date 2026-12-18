extends "fixture.gd"

# Cutscene objects (#73): vehicles, carts or gates placed, slid and removed by
# a script, or standing on the map from the start. Visual only.
const StageObject = preload("../game/battle/stage_object.gd")
const Field = preload("../game/battle/field.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const SceneScript = preload("../game/cutscene/scene_script.gd")
const Grid = preload("../game/battle/grid.gd")
const IMAGE := "art/portraits/master_00.png"

func map_with(extra: Dictionary) -> Board:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/maps/small.json"))
	data.merge(extra,true)
	var path := OS.get_temp_dir().path_join("hexpact_objects_%d.json" % Time.get_ticks_usec())
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var map := Board.new()
	map.read(path)
	DirAccess.remove_absolute(path)
	return map

func test_object_span_and_size() -> bool:
	var board := battle().board
	assert(StageObject.span(Vector2i(1,1),3,3)==[Vector2i(1,1),Vector2i(2,1),Vector2i(3,1)])
	assert(StageObject.facing_to(Vector2i(1,1),Grid.NONE)==3 and StageObject.facing_to(Vector2i(1,1),Vector2i(1,1))==3)
	assert(StageObject.facing_to(Vector2i(3,1),Vector2i(0,1))==0)
	var thing := StageObject.new()
	thing.setup(board,{"id":"cart","image":IMAGE,"at":[1,1],"cells":2},3)
	var middle := (Grid.center(board,Vector2i(1,1))+Grid.center(board,Vector2i(2,1)))*0.5
	var wide: bool = is_equal_approx(thing.pixel_size*thing.texture.get_width(),StageObject.WIDTH*2)
	var placed: bool = thing.position.is_equal_approx(middle) and thing.middle()==Vector2i(2,1) and thing.billboard==BaseMaterial3D.BILLBOARD_FIXED_Y
	thing.free()
	return wide and placed

func test_object_problems() -> bool:
	var board := battle().board
	var good := {"id":"cart","image":IMAGE,"at":[1,1]}
	assert(StageObject.problem(board,good,Grid.NONE)=="")
	var bad := [{"image":IMAGE,"at":[1,1]},{"id":"cart","image":"art/missing.png","at":[1,1]},
		{"id":"cart","image":IMAGE,"at":[9,9]},{"id":"cart","image":IMAGE,"at":[1,1],"cells":0},
		{"id":"cart","image":IMAGE,"at":[1,1],"cells":1.5},{"id":"cart","image":IMAGE,"at":[4,1],"cells":3}]
	for entry: Dictionary in bad:
		assert(StageObject.problem(board,entry,Grid.NONE)!="",str(entry))
	assert(StageObject.problem(board,{"id":"cart","image":IMAGE,"at":[1,1],"face":"nobody"},Grid.NONE)!="")
	# Map objects: bad entries and repeated ids are warned about and left out.
	var map := map_with({"objects":[good,{"id":"cart","image":IMAGE,"at":[2,2]},{"id":"gate","image":IMAGE,"at":[3,1],"face":[5,1],"cells":2,"battle":true},
		{"id":"boat","image":IMAGE,"at":[1,2],"battle":"yes"},"oops"]})
	var kept := StageObject.read(map).map(func(e: Dictionary) -> String: return e.id)
	return kept==["cart","gate"] and StageObject.read(battle().board).is_empty() and map.clone().objects==map.objects

# "scale" draws an object taller (or smaller) without spanning more cells (#83).
func test_object_scale() -> bool:
	var board := battle().board
	var plain := StageObject.new()
	plain.setup(board,{"id":"loco","image":IMAGE,"at":[1,1],"cells":2},0)
	var tall := StageObject.new()
	tall.setup(board,{"id":"loco","image":IMAGE,"at":[1,1],"cells":2,"scale":2.5},0)
	var drawn: bool = is_equal_approx(tall.pixel_size*tall.texture.get_width(),StageObject.WIDTH*2*2.5)
	# Same cells, same feet, same mirroring toward the left.
	tall.turn_to(1)
	plain.turn_to(1)
	var stands: bool = tall.position.is_equal_approx(plain.position) and tall.offset==plain.offset and tall.cover(tall.at)==plain.cover(plain.at)
	var mirrored: bool = tall.flip_h and tall.flip_h==plain.flip_h
	plain.free()
	tall.free()
	var good := {"id":"loco","image":IMAGE,"at":[1,1]}
	assert(StageObject.problem(board,good.merged({"scale":0.5}),Grid.NONE)=="" and StageObject.problem(board,good.merged({"scale":3}),Grid.NONE)=="")
	for bad: Variant in [0.2,4,"2",true,null]:
		assert(StageObject.problem(board,good.merged({"scale":bad}),Grid.NONE)!="",str(bad))
	return drawn and stands and mirrored

func test_cutscene_objects() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var scene := Cutscene.new()
	scene.board = map_with({"objects":[{"id":"gate","image":IMAGE,"at":[4,2]}]})
	scene.size = Vector2(1280,720)
	root.add_child(scene)
	var opening: bool = scene.things.has("gate") and scene.things.gate.get_parent()==scene.land
	scene.spawn("earth_1",Vector2i(0,1))
	scene.place_thing({"do":"place","id":"train","image":IMAGE,"at":[1,3],"cells":2,"face":[3,3]})
	var train: StageObject = scene.things.train
	var placed: bool = train.cover(train.at)==[Vector2i(1,3),Vector2i(2,3)] and train.modulate.a==0.0
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.4)
	placed = placed and train.modulate.a==1.0
	scene.turn("earth_1","train")
	var faced: bool = scene.actors.earth_1.facing==H.direction(Vector2i(0,1),Vector2i(2,3))
	var start := train.position
	scene.slide_thing({"do":"slide","id":"train","to":[3,3],"time":1.0})
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.5)
	var end := train.spot(scene.board,Vector2i(3,3))
	var halfway: bool = train.position.is_equal_approx(start.lerp(end,0.5)) and train.at==Vector2i(3,3)
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.6)
	var arrived: bool = train.position.is_equal_approx(end) and scene.spot("train")==end
	scene.remove_thing("train")
	var removed := not scene.things.has("train")
	var lines: Array = []
	var problems := SceneScript.check({"cast":{"hero":{"at":[0,1]}},"beats":[
		{"do":"place","id":"train","image":IMAGE,"at":[1,3],"cells":2,"face":"hero"},
		{"do":"slide","id":"train","to":[3,3],"time":0.5},{"do":"face","who":"hero","to":"train"},
		{"do":"remove","id":"train"},{"do":"slide","id":"gate","to":[5,2]},{"do":"remove","id":"gate"}]},lines,scene.board,{})
	var refused := SceneScript.check({"cast":{"hero":{"at":[0,1]}},"beats":[
		{"do":"place","id":"hero","image":IMAGE,"at":[1,3]},{"do":"place","id":"gate","image":IMAGE,"at":[1,3]},
		{"do":"place","id":"cart","image":"art/missing.png","at":[1,3]},{"do":"place","id":"cart","image":IMAGE,"at":[5,3],"cells":2},
		{"do":"slide","id":"cart","to":[1,1]},{"do":"remove","id":"cart"},{"do":"slide","id":"gate","to":[5,2],"time":-1}]},lines,scene.board,{})
	scene.free()
	return opening and placed and faced and halfway and arrived and removed and problems.is_empty() and refused.size()==7

func test_battle_shows_marked_objects() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var field := Field.new()
	field.size = Vector2(1280,720)
	root.add_child(field)
	var s := State.new()
	s.setup(map_with({"objects":[{"id":"gate","image":IMAGE,"at":[4,2],"battle":true},{"id":"cart","image":IMAGE,"at":[1,2]}]}),1,[{"id":"class_00"},{"id":"class_01"}])
	field.load_board(s,{0:{"id":"master_00"},1:{"id":"master_01"}},false)
	var shown: Array = field.land.get_children().filter(func(n: Node) -> bool: return n is StageObject).map(func(n: StageObject) -> String: return n.id)
	# A right-facing gate turns round with the camera.
	field.refresh()
	var plain: bool = not field.things[0].flip_h
	field.rotate_board()
	var turned: bool = field.things[0].flip_h
	field.free()
	# Decoration only: the cells stay free for units.
	return shown==["gate"] and s.board.contains(Vector2i(4,2)) and plain and turned

# Pictures face right: an object laid out toward the left mirrors, and the
# camera going round mirrors it again.
func test_object_mirrors_toward_the_left() -> bool:
	var thing := StageObject.new()
	var flips := []
	for facing: int in 6:
		thing.facing = facing
		thing.turn_to(1)
		var near: bool = thing.flip_h
		thing.turn_to(-1)
		flips.append([near,thing.flip_h])
	thing.free()
	return flips==[[true,false],[true,false],[false,true],[false,true],[false,true],[true,false]]
