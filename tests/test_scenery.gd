extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")
const Field = Battle.Field
const Style = Battle.Style
const Pack = Style.Pack
const Grid = Battle.Grid
const Terrain = preload("../game/battle/terrain.gd")
const Scenery = preload("../game/battle/scenery.gd")
const Snapshot = preload("../core/battle_save.gd")
const PICTURE := "art/terrain/grass_top.png"
const OTHER := "art/terrain/sand_top.png"

# Two sets built from demo pictures, plus one picture that is missing.
static func sets() -> Dictionary:
	return Pack.read_scenery({"default":"field","sets":{
		"harbor":{"name":{"zh":"港口","en":"Harbor"},"bank":OTHER,
			"terrain":{"terrain_plain":{"tops":[PICTURE,"art/terrain/missing_top.png",OTHER]},
				"terrain_grass":{"tops":["art/terrain/missing_top.png"]}},
			"vista":{"image":PICTURE,"parallax":0.3},"stars":80,
			"lights":[{"at":[0.5,0.5],"color":"ffd27a","size":0.02}],
			"night_light":[40,"8899ff",0.6,"556677","101020"],
			"props":[{"image":PICTURE,"terrain":["terrain_plain"],"density":1.0},
				{"image":OTHER,"terrain":["terrain_plain"],"density":0.5,"lit":true}]},
		"field":{"stars":10}}})

func test_demo_has_no_scenery() -> bool:
	assert(Field.SETS.sets.is_empty() and Field.SETS.default.is_empty())
	assert(Style.ornaments.is_empty() and not Pack.decor_available())
	var land := Terrain.new()
	var board: Board = battle().board
	land.build(board,Grid.cells(board))
	# Without a set every batch keeps its terrain index as the key.
	for key: int in land.batches:
		assert(key<Terrain.KEY_STEP)
	land.free()
	return true

func test_reading_sets_and_order() -> bool:
	var looks := sets()
	var harbor: Dictionary = looks.sets.harbor
	var plain: int = B.tiles["terrain_plain"]
	assert(looks.default=="field" and looks.sets.size()==2)
	# The missing picture drops out on its own; grass falls back to the theme art.
	assert(harbor.tops[plain].size()==2 and not harbor.tops.has(B.tiles["terrain_grass"]))
	assert(harbor.vista.image.ends_with(PICTURE) and is_equal_approx(harbor.vista.parallax,0.3))
	assert(harbor.lights.size()==1 and harbor.stars==80 and harbor.night_light.size()==5)
	assert(harbor.props.size()==2 and harbor.props[1].lit and harbor.name.en=="Harbor")
	assert(Pack.choose_scenery(looks,["harbor","field"])=="harbor")
	assert(Pack.choose_scenery(looks,[null,"unknown","field"])=="field")
	assert(Pack.choose_scenery(looks,["","unknown"])=="field")
	assert(Pack.choose_scenery(Pack.read_scenery(null),["harbor"]).is_empty())
	for broken: Variant in [[],{"sets":[]},{"sets":{"a":{}},"default":"b"}]:
		assert(not Pack.read_scenery(broken).sets.has("b"))
	assert(Pack.read_scenery({"sets":{"a":{"stars":5000,"vista":{"image":PICTURE,"distance":1}}}}).sets.a.stars==0)
	return true

func test_variants_stay_with_their_cells() -> bool:
	var board: Board = battle().board
	var harbor: Dictionary = sets().sets.harbor
	var picks := {}
	for p: Vector2i in Grid.cells(board):
		var v := Terrain.variant(p,3)
		assert(v>=0 and v<3 and v==Terrain.variant(p,3))
		picks[v] = true
	assert(picks.size()>1 and Terrain.variant(Vector2i(4,2),1)==0)
	var first := Terrain.new()
	first.build(board,Grid.cells(board),harbor)
	var second := Terrain.new()
	second.build(board,Grid.cells(board),harbor)
	assert(first.groups==second.groups)
	var plain: int = B.tiles["terrain_plain"]
	var banks := 0
	for key: int in first.groups:
		assert(Terrain.key_variant(key)<maxi(1,first.variant_count(Terrain.key_tile(key))))
		if Terrain.key_bank(key):
			banks += 1
			for p: Vector2i in first.groups[key]:
				assert(Terrain.bank_cell(board,p))
	assert(banks>0)
	# Grass lists only a missing picture, so it keeps the theme's own top.
	var grass: int = B.tiles["terrain_grass"]
	assert((first.surface(grass) as StandardMaterial3D).albedo_texture==Terrain.top(grass))
	assert((first.surface(plain,1) as StandardMaterial3D).albedo_texture.resource_path.ends_with(OTHER))
	first.free()
	second.free()
	return true

func test_decor_levels_reduce_props() -> bool:
	var board: Board = battle().board
	var scene := Scenery.new()
	scene.build(board,Grid.cells(board),sets().sets.harbor)
	var counts: Array[int] = []
	var batches: Array[int] = []
	for level: int in [2,1,0]:
		scene.decor = level
		counts.append(scene.prop_count())
		batches.append(scene.batch_count())
	assert(counts[0]>counts[1] and counts[1]>counts[2] and counts[2]==0)
	assert(batches[0]>=batches[1] and batches[1]>=batches[2] and batches[2]==1)
	# Reduced keeps every lit prop.
	var lamps: Dictionary = scene.kinds[1]
	scene.decor = 1
	assert(lamps.batch.multimesh.visible_instance_count==lamps.batch.multimesh.instance_count)
	var same := Scenery.placements(board,Grid.cells(board),sets().sets.harbor.props[1],7)
	assert(same==Scenery.placements(board,Grid.cells(board),sets().sets.harbor.props[1],7))
	scene.free()
	return true

func test_props_fade_but_never_pick() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var board: Board = battle().board
	var scene := Scenery.new()
	tree.root.add_child(scene)
	scene.build(board,Grid.cells(board),sets().sets.harbor)
	var lens := Camera3D.new()
	tree.root.add_child(lens)
	lens.position = Vector3(3,12,20)
	var kind: Dictionary = scene.kinds[0]
	var spot: Vector3 = kind.points[0]
	var hit: Array = scene.project(lens,1,spot,kind.size)
	var figures: Array[Rect2] = [hit[0]]
	var behind: Array[float] = [hit[1]+5.0]
	var before: Array[float] = [hit[1]-5.0]
	scene.occlude(lens,1,figures,behind)
	assert(scene.faded_count()>0)
	scene.occlude(lens,1,figures,before)
	assert(scene.faded_count()==0)
	# Picking reads only tiles and figures, so a prop's cell is still picked.
	var cell: Vector2i = Vector2i(0,0)
	var top := Grid.center(board,cell)
	assert(Grid.pick(board,Grid.cells(board),top+Vector3(0,10,0),Vector3.DOWN)==cell)
	lens.free()
	scene.free()
	return true

func test_skirmish_choice_and_saves() -> bool:
	var saved: Dictionary = Field.SETS
	Field.SETS = sets()
	var tree := Engine.get_main_loop() as SceneTree
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	tree.root.add_child(ui)
	ui.field.instant = true
	ui.choose_map(0)
	var follows: String = ui.state.board.scenery
	ui.choose_scenery(1)
	var picked: String = ui.state.board.scenery
	var batches := ui.field.backdrop.batch_count()
	ui.field.decor = 0
	var off := ui.field.backdrop.batch_count()
	ui.field.state.fixed_period = 2
	ui.field.refresh()
	var night: Color = ui.field.lens.sun.light_color
	var data := Snapshot.encode(ui.state)
	var back := Snapshot.decode(data)
	var old := data.duplicate(true)
	old.board.erase("scenery")
	var wrong := data.duplicate(true)
	wrong.board.scenery = 3
	ui.free()
	Field.SETS = saved
	assert(follows=="field" and picked=="harbor")
	assert(batches>off and night.is_equal_approx(Color("8899ff")))
	assert(back.board.scenery=="harbor" and Snapshot.decode(old).board.scenery.is_empty())
	assert(Snapshot.valid_board(old.board) and not Snapshot.valid_board(wrong.board))
	return true

func test_ornaments() -> bool:
	var look := Style.read_ornaments({"corners":{"top_left":{"image":"icon_day","scale":2},"bottom_right":"icon_night",
		"middle":"icon_day","top_right":{"image":"icon_day","scale":9}},
		"inset":{"image":"frame_panel","distance":6},"texture":"icon_clock","divider":"icon_pin"})
	assert(look.corners.keys().size()==2 and look.corners.has("top_left") and look.corners.has("bottom_right"))
	assert(look.inset.box.texture_margin_left==Style.margins.frame_panel.left and look.has("texture") and look.has("divider"))
	assert(Style.read_ornaments({"inset":{"image":"icon_day"}}).is_empty())
	var saved: Dictionary = Style.ornaments
	Style.ornaments = look
	var ok := true
	for panel: Rect2 in [Rect2(8,8,400,58),Rect2(872,8,408,704),Rect2(8,650,848,62),Rect2(1568,8,344,54)]:
		for kind: String in Style.KINDS:
			var band := Style.trim_margins(kind)
			var inner := panel.grow_individual(-band.x,-band.y,-band.z,-band.w)
			for spot: Rect2 in Style.corner_rects(panel,kind).values():
				ok = ok and panel.encloses(spot) and (not inner.has_area() or not spot.intersects(inner))
	Style.ornaments = saved
	return ok

func test_vista_in_view_after_rotation() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280,720)
	tree.root.add_child(viewport)
	var lens := Field.Lens.new()
	viewport.add_child(lens)
	lens.configure()
	var scene := Scenery.new()
	viewport.add_child(scene)
	var board := battle().board
	scene.build(board,Grid.cells(board),sets().sets.harbor)
	var original := lens.PITCH
	var ok := true
	for pitch: float in [35.0,41.0]:
		lens.PITCH = pitch
		for sign_x: int in [1,-1]:
			lens.sign_x = sign_x
			lens.fit(board.size,Vector2(viewport.size))
			scene.place(lens,sign_x)
			var center := lens.unproject_position(scene.vista.global_position)
			ok = ok and Rect2(Vector2.ZERO,viewport.size).has_point(center)
			var corner := scene.vista.to_global(scene.vista.mesh.get_aabb().end)
			var edge := lens.unproject_position(corner)
			ok = ok and absf(edge.y)<0.01 and edge.x>=viewport.size.x-0.01
	lens.PITCH = original
	viewport.free()
	return ok

# Before the first layout the view has no size: the vista waits, hidden, and
# never receives a transform with NaN or infinity in it.
func test_vista_waits_for_layout() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var viewport := SubViewport.new()
	viewport.size = Vector2i.ZERO
	tree.root.add_child(viewport)
	var lens := Field.Lens.new()
	viewport.add_child(lens)
	lens.configure()
	var scene := Scenery.new()
	viewport.add_child(scene)
	var board := battle().board
	scene.build(board,Grid.cells(board),sets().sets.harbor)
	# The field fits the camera to its size before the first layout, when that size is zero.
	lens.fit(board.size,Vector2.ZERO)
	scene.place(lens,1)
	var waited := not scene.vista.visible and scene.vista.global_transform.is_finite()
	viewport.size = Vector2i(1280,720)
	lens.fit(board.size,Vector2(viewport.size))
	scene.place(lens,1)
	var placed := scene.vista.visible and scene.vista.global_transform.is_finite() and scene.vista.global_position!=Vector3.ZERO
	viewport.free()
	return waited and placed

func cutscene(board: Variant, decor: int = 2) -> Variant:
	var scene: Variant = preload("../game/cutscene/cutscene.gd").new()
	scene.story = Battle.Campaign.new()
	scene.story.start("female","Iris","class_00")
	scene.board = board
	scene.decor = decor
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	return scene

# A cutscene draws the same scenery set as the battle it introduces: the stage's
# set, then the map's, then the theme default, with the backdrop and night light.
func test_cutscene_uses_stage_scenery() -> bool:
	var saved: Dictionary = Field.SETS
	var stage: Dictionary = Battle.Campaign.stages[0]
	var empty: Variant = cutscene(battle().board)
	var plain: bool = empty.look_id.is_empty() and empty.land.look.is_empty() and empty.backdrop.vista==null and empty.lens.night_light.is_empty()
	empty.free()
	Field.SETS = sets()
	stage.scenery = "harbor"
	var harbor: Dictionary = Field.SETS.sets.harbor
	var scene: Variant = cutscene(battle().board)
	var staged: bool = scene.look_id=="harbor" and scene.land.look==harbor and scene.backdrop.look==harbor
	var lit: bool = scene.lens.night_light==harbor.night_light and scene.backdrop.vista!=null
	var batches: int = scene.backdrop.batch_count()
	scene.free()
	var sparse: Variant = cutscene(battle().board,0)
	var fewer: bool = sparse.backdrop.batch_count()<batches
	sparse.free()
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = Battle.Campaign.new()
	ui.campaign.start("female","Iris","class_00")
	(Engine.get_main_loop() as SceneTree).root.add_child(ui)
	var matches: bool = ui.state.board.scenery=="harbor" and ui.field.land.look==harbor
	ui.free()
	stage.erase("scenery")
	var board := battle().board
	board.scenery = "harbor"
	var from_map: Variant = cutscene(board)
	var mapped: bool = from_map.look_id=="harbor"
	from_map.free()
	var fallback: Variant = cutscene(battle().board)
	var defaulted: bool = fallback.look_id=="field"
	fallback.free()
	Field.SETS = saved
	assert(plain and staged and lit and fewer)
	return matches and mapped and defaulted

# A later stage without its own map plays on the skirmish map at its index, in
# its scenes and its battle alike, so both pick the same map and scenery set.
func test_cutscene_fallback_map_matches_battle() -> bool:
	const Campaign = Battle.Campaign
	var extra: Dictionary = Campaign.stages[0].duplicate(true)
	extra.id = "stage_without_map"
	extra.erase("scenery")
	Campaign.stages.append(extra)
	var index := Campaign.stages.size()-1
	var story := Campaign.new()
	story.start("female","Iris","class_00")
	var expected := Battle.Board.new()
	expected.read(Style.Pack.resolve("maps/%s.json" % Campaign.maps[index%Campaign.maps.size()]))
	var scene: Variant = preload("../game/cutscene/cutscene.gd").new()
	scene.prepare(story,index,"pre","en",true)
	var played: Battle.Board = story.stage_board(index)
	var same: bool = scene.board.size==expected.size and scene.board.terrain==expected.terrain and played.terrain==expected.terrain
	var other: bool = Campaign.maps.size()<2 or expected.terrain!=story.stage_board(0).terrain
	scene.free()
	Campaign.stages.pop_back()
	return same and other

# Widening the window can keep a centred camera still; the vista still refits.
func test_cutscene_vista_refits_on_resize() -> bool:
	var saved: Dictionary = Field.SETS
	Field.SETS = sets()
	var scene: Variant = cutscene(battle().board)
	scene.update_backdrop()
	var narrow: float = scene.backdrop.vista.scale.x
	var camera: Transform3D = scene.lens.transform
	scene.view.size = Vector2i(2560,720)
	scene.lens.transform = camera
	scene.update_backdrop()
	var wide: float = scene.backdrop.vista.scale.x
	scene.free()
	Field.SETS = saved
	return wide>narrow

# #77: lit props with a light_radius light the tiles and figures around them.
static func lamp_set(radius: Variant) -> Dictionary:
	var prop := {"image":OTHER,"terrain":["terrain_plain"],"density":0.3,"lit":true,"glow":"ffaa66"}
	if radius!=null:
		prop.light_radius = radius
		prop.light_energy = 2
	return Pack.read_scenery({"sets":{"night":{"props":[prop]}}}).sets.night

func test_lamp_fields_read() -> bool:
	var lit := lamp_set(2)
	var plain := lamp_set(null)
	var wrong := lamp_set(9)
	return is_equal_approx(lit.props[0].light_radius,2.0) and is_equal_approx(lit.props[0].light_energy,2.0) \
		and plain.props[0].light_radius==0.0 and plain.props[0].light_energy==1.0 and wrong.props[0].light_radius==0.0

func test_lamps_light_tiles_and_figures() -> bool:
	var board: Board = battle().board
	var root := (Engine.get_main_loop() as SceneTree).root
	var scene := Scenery.new()
	root.add_child(scene)
	scene.build(board,Grid.cells(board),lamp_set(2))
	assert(not scene.lamps.is_empty() and scene.pool!=null)
	var lamp: Dictionary = scene.lamps[0]
	var reach: float = lamp.reach
	assert(is_equal_approx(reach,2*Grid.HALF*2) and lamp.energy==2.0)
	# Every hexagon covers a tile within reach of its lamp, and there is one batch for all of them.
	assert(scene.pool.multimesh.instance_count==scene.pool_cells.size() and scene.pool_cells.size()>1)
	for j: int in scene.pool_cells.size():
		var owner: Dictionary = scene.lamps[scene.pool_lamps[j]]
		var middle := Grid.center(board,scene.pool_cells[j])
		assert(Vector2(middle.x-owner.at.x,middle.z-owner.at.z).length()<owner.reach+1.0)
	# Each hexagon stays just inside the tile's rim.
	var widest := 0.0
	for v: Vector3 in scene.pool.multimesh.mesh.get_faces():
		widest = maxf(widest,v.length())
	assert(widest<1.0 and widest>0.97)
	var batches := scene.batch_count()
	# Dark by day, lit at night, nothing far away, and nothing with the decoration off.
	var spot: Vector3 = lamp.at
	scene.night = 0.0
	var day := scene.lamp_at(spot)
	scene.night = 1.0
	var close := scene.lamp_at(spot+Vector3(0.4,0,0))
	var far := scene.lamp_at(spot+Vector3(reach+0.1,0,0))
	var pooled: float = scene.pool_material.get_shader_parameter("night")
	scene.night = 0.5
	var dusk := scene.lamp_at(spot+Vector3(0.4,0,0))
	scene.decor = 0
	var off := scene.lamp_at(spot)
	var hidden: bool = not scene.pool.visible and scene.batch_count()==batches-2
	scene.free()
	var plain := Scenery.new()
	plain.build(board,Grid.cells(board),lamp_set(null))
	var none: bool = plain.lamps.is_empty() and plain.pool==null
	plain.free()
	return day==Vector3.ZERO and close.x>close.z and close.x>0.0 and far==Vector3.ZERO and pooled==1.0 \
		and dusk.is_equal_approx(close*0.5) and off==Vector3.ZERO and hidden and none

func test_piece_takes_lamp_light() -> bool:
	const Piece = Field.Piece
	var piece := Piece.new()
	piece.build(battle().units[0],"missing",Color.WHITE)
	piece.set_lamp(Vector3(0.5,0.3,0.1))
	var set: bool = piece.body.get_shader_parameter("lamp")==Vector3(0.5,0.3,0.1)
	piece.free()
	return set

# #79: a glow mask limits a lit prop's glow to its bright parts.
func test_glow_mask() -> bool:
	var board: Board = battle().board
	var looks := Pack.read_scenery({"sets":{"night":{"props":[
		{"image":OTHER,"terrain":["terrain_plain"],"density":0.3,"lit":true,"glow_mask":PICTURE},
		{"image":OTHER,"terrain":["terrain_plain"],"density":0.3,"lit":true,"glow_mask":"art/portraits/master_00.png"},
		{"image":OTHER,"terrain":["terrain_plain"],"density":0.3,"lit":true}]}}})
	var props: Array = looks.sets.night.props
	var read: bool = props[0].glow_mask.ends_with(PICTURE) and props[2].glow_mask.is_empty()
	var scene := Scenery.new()
	scene.build(board,Grid.cells(board),looks.sets.night)
	var masked: bool = scene.kinds[0].material.get_shader_parameter("masked")==true \
		and scene.kinds[0].material.get_shader_parameter("glow_mask")!=null
	# A mask of another size is dropped, so the prop glows all over as before.
	var wrong: bool = scene.kinds[1].material.get_shader_parameter("masked")==false
	var plain: bool = scene.kinds[2].material.get_shader_parameter("masked")==false
	scene.free()
	return read and masked and wrong and plain
