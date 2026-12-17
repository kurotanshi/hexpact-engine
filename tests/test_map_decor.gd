extends "fixture.gd"

# Hand-placed map decorations (#72): single pictures and connected lines
# such as rails or roads, drawn on tile tops. Visual only.
const MapDecor = preload("../game/battle/map_decor.gd")
const Scenery = preload("../game/battle/scenery.gd")
const Field = preload("../game/battle/field.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const Grid = preload("../game/battle/grid.gd")
const Hex = preload("res://core/hex.gd")
const IMAGE := "art/portraits/master_00.png"

func map_with(extra: Dictionary) -> Board:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/maps/small.json"))
	data.merge(extra,true)
	var path := OS.get_temp_dir().path_join("hexpact_decor_%d.json" % Time.get_ticks_usec())
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var map := Board.new()
	map.read(path)
	DirAccess.remove_absolute(path)
	return map

# Facings: 0 west, 1 north-west, 2 north-east, 3 east, 4 south-east, 5 south-west.
func test_decor_pieces() -> bool:
	var cases := [
		[[], "", 0], [[3], "end", 0], [[0], "end", 3], [[2], "end", 1],
		[[0,3], "straight", 0], [[1,4], "straight", 2], [[2,5], "straight", 1],
		[[1,3], "bend", 0], [[3,5], "bend", 4], [[0,2], "bend", 1],
		[[2,3], "sharp", 0], [[3,4], "sharp", 5], [[0,1], "sharp", 2],
		[[0,2,4], "", 0]]
	for row: Array in cases:
		var facings: Array[int] = []
		facings.assign(row[0])
		var choice := MapDecor.piece(facings)
		assert(choice.piece==row[1] and choice.turn==row[2],str(row,choice))
	# Neighbours in the same entry give the links, on both row parities.
	var start := Vector2i(1,1)
	var second := Hex.neighbor(start,3)
	var third := Hex.neighbor(second,4)
	var fourth := Hex.neighbor(third,5)
	var line: Array[Vector2i] = [start,second,third,fourth]
	assert(MapDecor.links(second,line)==[0,4])
	assert(MapDecor.links(third,line)==[1,5])
	assert(MapDecor.links(fourth,line)==[2])
	assert(MapDecor.links(start,line)==[3])
	return MapDecor.picture_for("res://x/track.png","")=="res://x/track.png" and MapDecor.picture_for("res://x/track.png","bend")==""

func test_decor_reading() -> bool:
	var map := map_with({"decor":[{"image":IMAGE,"cells":[[1,1],[2,1],[1,1]],"connect":true},{"image":IMAGE,"cells":[[4,2]]},
		{"image":"art/missing.png","cells":[[0,0]]},{"image":IMAGE,"cells":[[9,9]]},{"image":IMAGE,"cells":[]},
		{"image":IMAGE,"cells":[[0,0]],"connect":"yes"},{"image":IMAGE,"cells":[[0.5,0]]},"crate"]})
	var entries := MapDecor.read(map)
	var kept: bool = entries.size()==2 and entries[0].cells==[Vector2i(1,1),Vector2i(2,1)] and entries[0].connect and not entries[1].connect
	var plain := Board.new()
	plain.read("res://tests/maps/small.json")
	return kept and MapDecor.read(plain).is_empty() and MapDecor.covered(map).keys()==[Vector2i(1,1),Vector2i(2,1),Vector2i(4,2)] and map.clone().decor==map.decor

func test_props_skip_decor() -> bool:
	var map := battle().board
	var tiles := Grid.cells(map)
	var every := {"terrain":[0,1,2,3,4,5],"density":1.0,"lit":true}
	var all := Scenery.placements(map,tiles,every,7)
	var first: Vector2i = all[0].cell
	var clear := {first:true}
	var spots := Scenery.placements(map,tiles,every,7,clear)
	return spots.size()==all.size()-1 and not spots.any(func(s: Dictionary) -> bool: return s.cell==first)

func test_decor_drawn_on_tiles() -> bool:
	var map := map_with({"decor":[{"image":IMAGE,"cells":[[1,1],[2,1],[3,1]],"connect":true},{"image":IMAGE,"cells":[[4,2]]}]})
	var layer := MapDecor.new()
	layer.build(map)
	var count := layer.placed.size()==4
	# No pieces beside the picture: every cell falls back to it, turned as its piece would be.
	var middle: Dictionary = layer.placed[1]
	var turned: bool = middle.piece=="straight" and is_equal_approx(middle.node.rotation.y,0.0) and middle.image==Grid.Pack.resolve(IMAGE)
	var west_end: Dictionary = layer.placed[2]
	turned = turned and west_end.piece=="end" and is_equal_approx(west_end.node.rotation.y,PI)
	var on_top: bool = middle.node.position.is_equal_approx(Grid.center(map,Vector2i(2,1))+Vector3.UP*MapDecor.LIFT)
	layer.free()
	return count and turned and on_top

func test_battle_and_cutscene_draw_decor() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var map := map_with({"decor":[{"image":IMAGE,"cells":[[1,1],[2,1]],"connect":true}]})
	var field := Field.new()
	field.size = Vector2(1280,720)
	root.add_child(field)
	var s := State.new()
	s.setup(map,1,[{"id":"class_00"},{"id":"class_01"}])
	field.load_board(s,{0:{"id":"master_00"},1:{"id":"master_01"}},false)
	var battle_count: int = field.decor_layer.placed.size()
	field.free()
	var scene := Cutscene.new()
	scene.board = map
	scene.size = Vector2(1280,720)
	root.add_child(scene)
	var scene_count: int = scene.decor_layer.placed.size()
	scene.free()
	var plain := Field.new()
	root.add_child(plain)
	plain.load_board(battle(),{0:{"id":"master_00"},1:{"id":"master_01"}},false)
	var none: bool = plain.decor_layer.placed.is_empty()
	plain.free()
	return battle_count==2 and scene_count==2 and none
