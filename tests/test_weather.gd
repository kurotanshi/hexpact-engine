extends "fixture.gd"

# Map weather (#71): rain, snow and fog over the field in battle and in the
# map's cutscenes, changed mid-scene with "weather". Visual only.
const Weather = preload("../game/battle/weather.gd")
const Field = preload("../game/battle/field.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const SceneScript = preload("../game/cutscene/scene_script.gd")

func map_with(extra: Dictionary) -> Board:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/maps/small.json"))
	data.merge(extra,true)
	var path := OS.get_temp_dir().path_join("hexpact_weather_%d.json" % Time.get_ticks_usec())
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var map := Board.new()
	map.read(path)
	DirAccess.remove_absolute(path)
	return map

func test_map_weather_values() -> bool:
	var plain := Board.new()
	plain.read("res://tests/maps/small.json")
	var rainy := map_with({"weather":"rain"})
	var kinds := [Weather.kind_of(plain.weather,"map"),Weather.kind_of(rainy.weather,"map"),Weather.kind_of(rainy.clone().weather,"map"),
		Weather.kind_of("hail","map"),Weather.kind_of(3,"map"),Weather.kind_of("none","map"),Weather.kind_of("","map")]
	return kinds==["none","rain","rain","none","none","none","none"]

func test_weather_layer() -> bool:
	var layer := Weather.new()
	var hidden := not layer.visible and layer.show_behind_parent and layer.mouse_filter==Control.MOUSE_FILTER_IGNORE
	layer.show_kind("snow")
	var snow: bool = layer.visible and layer.values.snow==1.0 and layer.material.get_shader_parameter("snow")==1.0 and layer.values.rain==0.0
	layer.show_kind("none")
	var cleared := not layer.visible
	layer.show_kind("fog")
	layer.still = true
	layer._process(0.5)
	var held := layer.clock==0.0
	layer.still = false
	layer._process(0.5)
	var moving := is_equal_approx(layer.clock,0.5)
	layer.free()
	return hidden and snow and cleared and held and moving and Weather.goal("rain",0.5)=={"rain":0.5,"snow":0.0,"fog":0.0}

func test_battle_shows_map_weather() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var results: Array[bool] = []
	for kind: String in ["rain",""]:
		var field := Field.new()
		field.size = Vector2(1280,720)
		root.add_child(field)
		var s := State.new()
		s.setup(map_with({"weather":kind}) if kind else battle().board,1,[{"id":"class_00"},{"id":"class_01"}])
		field.load_board(s,{0:{"id":"master_00"},1:{"id":"master_01"}},false)
		var below_marks: bool = field.weather.show_behind_parent and field.weather.get_index()<field.get_child_count()
		results.append(below_marks and field.weather.visible==(kind=="rain"))
		field.free()
	return results==[true,true]

func test_cutscene_weather() -> bool:
	var root := (Engine.get_main_loop() as SceneTree).root
	var scene := Cutscene.new()
	scene.board = map_with({"weather":"snow"})
	scene.size = Vector2(1280,720)
	root.add_child(scene)
	# The map's weather shows from the start, under the flashback tone.
	var opening: bool = scene.weather.visible and scene.weather.values.snow==1.0 and scene.weather.get_index()<scene.tone.get_index()
	scene.change_weather({"do":"weather","to":"rain","time":1.0})
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.5)
	var halfway: bool = is_equal_approx(scene.weather.values.snow,0.5) and is_equal_approx(scene.weather.values.rain,0.5)
	for tween: Tween in scene.clips.duplicate():
		tween.custom_step(0.6)
	var rain: bool = scene.weather.values.rain==1.0 and scene.weather.values.snow==0.0
	scene.change_weather({"do":"weather","to":"fog","time":0,"strength":0.4})
	var fog: bool = is_equal_approx(scene.weather.values.fog,0.4)
	scene.change_weather({"do":"weather","to":"none","time":0})
	var clear: bool = not scene.weather.visible
	var lines: Array = []
	var problems := SceneScript.check({"beats":[{"do":"weather","to":"rain","time":0},{"do":"weather","to":"none","strength":0.5}]},lines,scene.board,{})
	var refused := SceneScript.check({"beats":[{"do":"weather"},{"do":"weather","to":"hail"},{"do":"weather","to":["rain"]},
		{"do":"weather","to":"rain","time":-1},{"do":"weather","to":"snow","strength":2}]},lines,scene.board,{})
	scene.free()
	return opening and halfway and rain and fog and clear and problems.is_empty() and refused.size()==5
