extends "fixture.gd"

const Campaign = preload("../game/campaign.gd")
const Battle = preload("../game/battle/battle.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const ScriptCheck = Cutscene.SceneScript
const Style = Battle.Style

func test_advisor_walk() -> bool:
	var board := battle().board
	var script := {"beats":[
		{"do":"place","who":"advisor","at":[0,3]},
		{"do":"move","who":"advisor","to":[1,3]},
		{"do":"face","who":"advisor","to":[0,3]},
		{"do":"leave","who":"advisor","to":[2,3]}]}
	assert(not ScriptCheck.check(script,[],board,Campaign.masters).is_empty())
	var original: Variant = Style.config.advisor
	Style.config.advisor = {"presence":"actor"}
	var errors := ScriptCheck.check(script,[],board,Campaign.masters)
	var floating := ScriptCheck.floats({"hero":true},"advisor")
	Style.config.advisor = original
	assert(errors.is_empty(),str(errors))
	return not floating and ScriptCheck.floats({"hero":true},"advisor")

func test_advisor_staged_actor() -> bool:
	var original: Variant = Style.config.advisor
	var textures := Style.textures.duplicate()
	Style.config.advisor = {"presence":"actor"}
	var atlas := Style.art("master_00_motion","sprites")
	Style.textures["sprites/advisor_motion"] = atlas
	var scene := Cutscene.new()
	scene.story = Campaign.new()
	scene.story.start("male","Test","class_00")
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	scene.instant = true
	scene.scene = {"cast":{"hero":{"at":[0,1]}}}
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	scene.perform({"do":"place","who":"advisor","at":[0,3]})
	var ok := scene.present("advisor") and not scene.advisor_sprite
	if ok:
		var piece: Cutscene.Piece = scene.actors.advisor.piece
		ok = piece.sprite.texture==atlas and scene.top_of("advisor")==scene.head(piece)
		scene.perform({"do":"move","who":"advisor","to":[1,3]})
		scene.clips[0].custom_step(1.0)
		ok = ok and scene.cell_of("advisor")==Vector2i(1,3)
		scene.turn("advisor",[0,3])
		ok = ok and scene.actors.advisor.facing==0
		scene.perform({"do":"leave","who":"advisor","to":[2,3]})
		scene.clips[0].custom_step(1.0)
		ok = ok and not scene.present("advisor")
	scene.free()
	Style.textures = textures
	Style.config.advisor = original
	return ok

func test_stage_advisor() -> bool:
	var story := Campaign.new()
	story.start("male","Test","class_00")
	var saved := Campaign.stages
	Campaign.stages = saved.duplicate(true)
	var stage: Dictionary = Campaign.stages[story.selected]
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = story
	ui._ready()
	stage.advisor = null
	ui.hud.zones.clear()
	ui.hud.advisor()
	var hidden := ui.hud.advisor_id().is_empty() and ui.hud.zones.is_empty()
	stage.advisor = "master_01"
	var other := ui.hud.advisor_id()
	var title := ui.hud.advisor_content()[0]
	var image := ui.hud.advisor_art(other,"tip")
	stage.advisor = "missing"
	var invalid := Campaign.validation_error()
	stage.erase("advisor")
	var standard := ui.hud.advisor_id()
	ui.free()
	Campaign.stages = saved
	return hidden and other=="master_01" and title==story.speaker_name(other,"zh") and image==story.face_art(other) and "advisor" in invalid and standard=="advisor"

func test_dialogue_portrait() -> bool:
	var story := Campaign.new()
	story.start("male","Test","class_00")
	var entries := [{"speaker":"advisor","portrait":"worried","text":{"zh":"說明","en":"Hint"}}]
	var line := story.localized(entries,"en")[0]
	var textures := Style.textures.duplicate()
	var artwork := Style.art("master_00","portraits")
	Style.textures["portraits/advisor_worried"] = artwork
	var selected := story.face_art(line.speaker,line.get("portrait"))
	var fallback := story.face_art("advisor","missing")
	var normal := story.face_art("advisor")
	Style.textures = textures
	return selected==artwork and fallback==normal and normal!=artwork
