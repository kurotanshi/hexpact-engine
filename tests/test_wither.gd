extends "fixture.gd"

const Cutscene = preload("../game/cutscene/cutscene.gd")
const GEM := Vector2i(3,1)
const OTHER := Vector2i(0,1)

func test_crystal_wither() -> bool:
	var scene := Cutscene.new()
	scene.board = battle().board
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	var mat: ShaderMaterial = scene.land.gems[GEM].material_override
	var other: ShaderMaterial = scene.land.gems[OTHER].material_override
	var original: Color = other.get_shader_parameter("side_color")
	scene.wither(Vector2i.ZERO)
	var ok := scene.clips.is_empty()
	scene.wither(GEM)
	if scene.clips.size()!=1:
		scene.free()
		return false
	var tween := scene.clips[0]
	tween.custom_step(0.6)
	ok = ok and is_equal_approx(mat.get_shader_parameter("wither"),0.5)
	tween.custom_step(0.6)
	ok = ok and is_equal_approx(mat.get_shader_parameter("wither"),1.0)
	for key: String in ["base_color","side_color","tip_color"]:
		ok = ok and mat.get_shader_parameter(key)==Cutscene.Style.c("mist")
	ok = ok and other.get_shader_parameter("side_color")==original
	scene.free()
	return ok

func test_standard_material_wither() -> bool:
	var scene := Cutscene.new()
	scene.board = battle().board
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	var mat := StandardMaterial3D.new()
	scene.land.gems[GEM].material_override = mat
	scene.wither(GEM)
	scene.clips[0].custom_step(1.2)
	scene.free()
	return mat.albedo_color.is_equal_approx(Cutscene.Style.c("mist")) and is_zero_approx(mat.emission_energy_multiplier)
