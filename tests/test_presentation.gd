extends "fixture.gd"

const Triggers = preload("../game/battle/dialogue_triggers.gd")
const Grid = preload("../game/battle/grid.gd")
const Terrain = preload("../game/battle/terrain.gd")
const Style = preload("../game/battle/skin.gd")
const Menu = preload("../game/menu.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const Snapshot = preload("../core/battle_save.gd")
const NAMES := {0:{"id":"master_00"},1:{"id":"master_01"}}

func placed_state(placements: Array) -> State:
	var map := Board.new()
	map.read("res://tests/maps/small.json")
	map.placements = placements
	var s := State.new()
	s.setup(map,1,[{"id":"class_00"},{"id":"class_01"}])
	return s

const PLACED := [{"side":1,"creature":"earth_1","x":0,"y":3,"id":"gatekeeper"},
	{"side":0,"creature":"earth_1","x":1,"y":3,"id":"scout"},
	{"side":1,"creature":"earth_1","x":2,"y":3}]

func test_placed_unit_ids() -> bool:
	var s := placed_state(PLACED.duplicate(true))
	assert(s.setup_error.is_empty() and s.units.size()>=5)
	assert(s.board.placed_ids()==["gatekeeper","scout"])
	assert(s.board.placed_serial("gatekeeper")==2 and s.units[2].pos==Vector2i(0,3))
	assert(s.board.placed_serial("scout")==3 and s.board.placed_serial("nobody")==-1)
	assert(Snapshot.valid_board(Snapshot.encode(s).board))
	for bad: Variant in ["hero","", 5, "master_01", "scout"]:
		var rows := PLACED.duplicate(true)
		rows[0].id = bad
		var broken := placed_state(rows)
		assert(not broken.setup_error.is_empty())
		var saved: Dictionary = Snapshot.encode(s).board
		saved.placements = rows
		assert(not Snapshot.valid_board(saved))
	return true

func test_dialogue_names_placed_units() -> bool:
	var s := placed_state(PLACED.duplicate(true))
	var triggers := Triggers.new(NAMES)
	assert(triggers.valid_condition({"type":"death","target":"gatekeeper"},s.board))
	assert(triggers.valid_condition({"type":"attack","by":"scout","target":"gatekeeper"},s.board))
	assert(triggers.valid_condition({"type":"adjacent","a":"hero","b":"scout"},s.board))
	assert(not triggers.valid_condition({"type":"death","target":"ghost"},s.board))
	var keeper: Unit = s.units[2]
	keeper.hp = 0
	keeper.flags |= Unit.DEAD
	assert(triggers.subject(s,null,{"type":"death","target":"gatekeeper"},[{"type":"death","unit":2}])==keeper.pos)
	assert(triggers.master_for(s,"gatekeeper")==null and triggers.master_for(s,"gatekeeper",true)==keeper)
	assert(triggers.camera_target(s,{"camera":"scout"})==s.units[3].pos)
	assert(triggers.camera_target(s,{"camera":"master_01"})==s.units[1].pos)
	assert(triggers.camera_target(s,{})==Grid.NONE)
	var ok: bool = triggers.partner(s,{"type":"attack","by":"scout","target":"master_01"})==s.units[3].pos
	return ok and triggers.partner(s,{"type":"death","target":"scout"})==Grid.NONE

func test_tile_surface_offset() -> bool:
	var saved := Grid.STYLES
	var board := battle().board
	var gem := Vector2i(0,1)
	var tile := board.tile(gem)
	var before := Grid.center(board,gem)
	Grid.STYLES = {tile:{"surface":0.06,"material":""}}
	var lifted := Grid.center(board,gem)
	assert(is_equal_approx(lifted.y-before.y,0.06))
	# Picking hits the raised top, just above the old one.
	var eye := lifted+Vector3(0,5,0)
	assert(Grid.pick(board,Grid.cells(board),eye+Vector3(0,0,0.03),Vector3.DOWN)==gem)
	assert(Grid.center(board,Vector2i(0,0)).y==0.0)
	Grid.STYLES = saved
	return Terrain.crystal_material(tile).shader==preload("../game/battle/crystal.gdshader")

func test_tile_styles_from_theme() -> bool:
	var had: bool = Style.config.has("tile_styles")
	Style.config.tile_styles = {"terrain_crystal1":{"surface":0.05},"terrain_plain":{"surface":1,"material":"missing.tres"},"terrain_lava":{}}
	var styles := Style.Pack.tile_styles()
	var ok: bool = styles.size()==2 and is_equal_approx(styles[12].surface,0.05)
	ok = ok and styles[0].surface==0.0 and styles[0].material==""
	if not had:
		Style.config.erase("tile_styles")
	return ok and Style.Pack.tile_material("")==null

# Exported builds keep only a .remap stub at a text resource's path (#66);
# a theme material found that way is still accepted and loaded.
func test_tile_material_through_remap() -> bool:
	var had: bool = Style.config.has("tile_styles")
	var stub := Style.Pack.path(Style.Pack.id,"remap_probe.gdshader")
	var file := FileAccess.open(stub+".remap",FileAccess.WRITE)
	file.store_string("[remap]\n\npath=\"res://game/battle/crystal.gdshader\"\n")
	file.close()
	Style.config.tile_styles = {"terrain_crystal1":{"material":"remap_probe.gdshader"}}
	var styles := Style.Pack.tile_styles()
	var only_remap: bool = not FileAccess.file_exists(stub) and Style.Pack.exists(stub)
	var material := Style.Pack.tile_material(stub) as ShaderMaterial
	var loaded: bool = material!=null and material.shader.code==preload("../game/battle/crystal.gdshader").code
	DirAccess.remove_absolute(stub+".remap")
	if not had:
		Style.config.erase("tile_styles")
	var accepted: bool = styles.size()==1 and styles[12].material==stub
	return accepted and only_remap and loaded and not Style.Pack.exists("") and not Style.Pack.exists(Style.Pack.path(Style.Pack.id,"missing.tres"))

func test_companion_settings() -> bool:
	var config := Style.config
	assert(is_equal_approx(Style.Pack.companion().pixel_size,0.044) and not Style.Pack.companion().has("offset"))
	config.piece_pixel_size = 0.022
	assert(is_equal_approx(Style.Pack.companion().pixel_size,0.022))
	config.companion = {"pixel_size":0.044,"offset":[0.6,1.1]}
	var chosen := Style.Pack.companion()
	assert(is_equal_approx(chosen.pixel_size,0.044) and chosen.offset.is_equal_approx(Vector2(0.6,1.1)))
	config.companion = {"offset":[9,0]}
	var ok: bool = not Style.Pack.companion().has("offset")
	config.erase("companion")
	config.erase("piece_pixel_size")
	return ok

func test_class_columns_and_summaries() -> bool:
	assert(Menu.configured_columns({})==0)
	assert(Menu.configured_columns({"columns":3})==3 and Menu.configured_columns({"columns":2.0})==2)
	for bad: Variant in [0,5,1.5,"3",true]:
		assert(Menu.configured_columns({"columns":bad})==0)
	var spells := Style.Pack.records("spells")
	for id: String in spells:
		assert(spells[id].summary.zh==spells[id].description.zh and spells[id].summary.has("en"))
	# Tutorial tips describe what to look at, not where it sits on screen.
	for key: String in ["first"]:
		assert(not Style.terms.tips[key].zh.contains("右欄"))
	return true

func test_cutscene_settings() -> bool:
	var scene := Cutscene.new()
	scene.speed = 9
	var fastest := scene.speed
	scene.speed = 0
	var ok: bool = fastest==4 and scene.speed==1 and not scene.instant
	scene.free()
	return ok

func test_cutscene_camera_and_effect_clocks() -> bool:
	var scene := Cutscene.new()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	scene.instant = true
	scene.lens.distance = 10.0
	scene.camera({"to":"overview","time":1.0})
	var cut := scene.clips.is_empty() and is_equal_approx(scene.lens.distance,scene.lens.fitted)
	scene.instant = false
	scene.speed = 4
	scene.shaking = 0.4
	scene.emotes.append({"age":0.0})
	scene._process(0.1)
	var synced := scene.shaking==0.0 and is_equal_approx(scene.emotes[0].age,0.4)
	scene.free()
	return cut and synced

func test_cutscene_wither_crystal() -> bool:
	var scene := Cutscene.new()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	assert(not scene.land.gems.is_empty())
	var cell: Vector2i = scene.land.gems.keys()[0]
	var gem: ShaderMaterial = scene.land.gems[cell].material_override
	scene.wither(cell)
	var running := scene.clips.size()==1
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(Cutscene.WITHER_TIME+0.1)
	var mist := Style.c("mist")
	var faded := is_equal_approx(gem.get_shader_parameter("fade"),1.0) and is_equal_approx(gem.get_shader_parameter("capture"),1.0)
	for key: String in Cutscene.GEM_COLORS:
		faded = faded and (gem.get_shader_parameter(key) as Color).is_equal_approx(mist)
		faded = faded and (gem.get_shader_parameter("old_"+key) as Color).is_equal_approx(mist)
	# The other crystals keep their colours, and a plain hex has nothing to fade.
	var other: Vector2i = scene.land.gems.keys()[-1]
	var kept: bool = other==cell or not (scene.land.gems[other].material_override.get_shader_parameter("base_color") as Color).is_equal_approx(mist)
	scene.wither(Vector2i(-1,-1))
	var quiet := scene.clips.is_empty()
	scene.free()
	return running and faded and kept and quiet

# Flashback tones (#67): gray, sepia and a vignette over the field, mixed in
# over the given time and back to the plain colors with "none".
func test_cutscene_flashback_filter() -> bool:
	const SceneScript = preload("../game/cutscene/scene_script.gd")
	var scene := Cutscene.new()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	assert(not scene.tone.visible and scene.tone.show_behind_parent and scene.tone.get_index()>0)
	scene.filter({"do":"filter","to":"sepia","time":0,"vignette":0.5})
	var material: ShaderMaterial = scene.tone.material
	var sepia: bool = scene.tone.visible and is_equal_approx(material.get_shader_parameter("sepia"),1.0) and is_equal_approx(material.get_shader_parameter("vignette"),0.5)
	scene.filter({"do":"filter","to":"gray","time":1.0,"strength":0.6})
	var running := scene.clips.size()==1
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.5)
	var halfway: bool = is_equal_approx(scene.tone_values.gray,0.3) and is_equal_approx(scene.tone_values.sepia,0.5)
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.6)
	var gray: bool = is_equal_approx(material.get_shader_parameter("gray"),0.6) and is_equal_approx(material.get_shader_parameter("sepia"),0.0) and is_equal_approx(material.get_shader_parameter("vignette"),0.0)
	scene.filter({"do":"filter","to":"none","time":0})
	var cleared: bool = not scene.tone.visible and scene.tone_values.values().all(func(v: float) -> bool: return v==0.0)
	# "dialogue" moves the tone over the scene's own drawing, still under the controls.
	scene.filter({"do":"filter","to":"gray","time":0,"dialogue":true})
	var whole: bool = not scene.tone.show_behind_parent and scene.tone.get_index()<scene.controls.get_index()
	scene.filter({"do":"filter","to":"sepia","time":0})
	whole = whole and scene.tone.show_behind_parent
	var lines: Array = []
	var problems := SceneScript.check({"beats":[{"do":"filter","to":"sepia","time":0},{"do":"filter","to":"none"}]},lines,scene.board,{})
	var refused := SceneScript.check({"beats":[{"do":"filter","to":"blue"},{"do":"filter","to":"gray","time":-1},{"do":"filter","to":"gray","vignette":2},{"do":"filter","to":"gray","dialogue":"yes"}]},lines,scene.board,{})
	scene.free()
	return sepia and running and halfway and gray and cleared and whole and problems.is_empty() and refused.size()==4

# The button row moved to its own node above the tone; clicks still reach it.
func test_cutscene_controls_above_tone() -> bool:
	var scene := Cutscene.new()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	var above: bool = scene.controls.get_index()>scene.tone.get_index() and not scene.controls.show_behind_parent and scene.controls.mouse_filter==Control.MOUSE_FILTER_IGNORE
	scene.controls.zones.append({"rect":Rect2(1000,18,150,40),"callback":scene.skip})
	var wired: bool = scene.hit(Vector2(1050,30)).callback==Callable(scene,"skip") and scene.hit(Vector2(640,400)).is_empty()
	scene.free()
	return above and wired
