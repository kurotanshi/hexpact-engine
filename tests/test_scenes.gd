extends "fixture.gd"

const Campaign = preload("../game/campaign.gd")
const SceneScript = preload("../game/cutscene/scene_script.gd")
const Style = preload("../game/battle/skin.gd")

# Every staging script must use each dialogue line once, in order, on tiles
# its actors can stand on.
func test_scene_scripts() -> bool:
	var campaign := Campaign.new()
	campaign.start("female","Iris","class_17")
	var found := 0
	for stage: Dictionary in Campaign.stages:
		for phase: String in ["pre","post","defeat"]:
			var scene := SceneScript.read(stage.id,phase)
			if scene.is_empty():
				continue
			found += 1
			var lines: Array = Style.Pack.dictionary("dialogue/%s.json" % stage.id).get(phase,[])
			var problems := SceneScript.check(scene,lines,campaign.stage_board(Campaign.stages.find(stage)),Campaign.masters)
			assert(problems.is_empty(),"%s %s: %s" % [stage.id,phase,"; ".join(problems)])
	return found==0 if Style.Pack.id=="demo" else found>0

func test_walk_ignores_zoc() -> bool:
	var s: State = battle()
	var u: Unit = s.units[0]
	s.units[1].pos = Vector2i(2, 2)
	var dest := Vector2i(2, 1)
	assert(not M.routes(s, u).stops.has(dest))
	return SceneScript.route(s.board, u.id, u.pos, dest) == [Vector2i(1, 1), dest]
