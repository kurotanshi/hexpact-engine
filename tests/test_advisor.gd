extends "fixture.gd"

# The advisor as an optional theme feature: a figure that walks in scenes,
# a per-stage advisor panel, and per-line portrait variants.

const Main = preload("../game/main.gd")
const Battle = Main.Battle
const Campaign = Main.Campaign
const SceneScript = preload("../game/cutscene/scene_script.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")
const Style = preload("../game/battle/skin.gd")
const Save = preload("../core/battle_save.gd")

# Runs body with theme.json companion set to value, then restores it.
func with_companion(value: Variant, body: Callable) -> Variant:
	var had := Style.Pack.config.has("companion")
	var old: Variant = Style.Pack.config.get("companion")
	Style.Pack.config.companion = value
	var result: Variant = body.call()
	if had:
		Style.Pack.config.companion = old
	else:
		Style.Pack.config.erase("companion")
	return result

func story() -> Campaign:
	var campaign := Campaign.new()
	campaign.start("female","Iris","class_00")
	return campaign

func test_companion_presence_setting() -> bool:
	assert(not Style.Pack.advisor_acts() and Style.Pack.companion().presence=="float")
	assert(with_companion({"presence":"actor"},Style.Pack.advisor_acts))
	assert(not with_companion({"presence":"walk"},Style.Pack.advisor_acts))
	return Style.Pack.advisor_art()==str(Style.config.advisor).trim_suffix("_")

const WALKS := {"cast":{"hero":{"at":[0,1]}},"beats":[
	{"do":"enter","who":"advisor","at":[1,1]},
	{"do":"walk","who":"advisor","to":[2,1]},
	{"do":"face","who":"advisor","to":"hero"},
	{"do":"emote","who":"advisor","icon":"note"},
	{"do":"leave","who":"advisor","to":[3,1]}]}

func test_scene_check_follows_presence() -> bool:
	var board := battle().board
	var floating := SceneScript.check(WALKS,[],board,Campaign.masters)
	assert(not floating.is_empty() and floating[0].contains("advisor cannot enter"))
	var acting: PackedStringArray = with_companion({"presence":"actor"},
		func() -> PackedStringArray: return SceneScript.check(WALKS,[],board,Campaign.masters))
	assert(acting.is_empty(),"; ".join(acting))
	var cast := {"cast":{"advisor":{"at":[1,1]}},"beats":[]}
	assert(not SceneScript.check(cast,[],board,Campaign.masters).is_empty())
	# A floating advisor emotes beside the hero; an acting one only where it stands.
	var beside := {"cast":{"hero":{"at":[0,1]}},"beats":[{"do":"emote","who":"advisor","icon":"note"}]}
	assert(SceneScript.check(beside,[],board,Campaign.masters).is_empty())
	return not with_companion({"presence":"actor"},
		func() -> PackedStringArray: return SceneScript.check(beside,[],board,Campaign.masters)).is_empty()

func settle(scene: Cutscene) -> void:
	for i: int in 40:
		if scene.clips.is_empty():
			return
		for tween: Tween in scene.clips.duplicate():
			if tween.is_valid():
				tween.custom_step(2.0)

func test_acting_advisor_walks_in_scene() -> bool:
	return with_companion({"presence":"actor"},func() -> bool:
		var scene := Cutscene.new()
		scene.story = story()
		scene.board = battle().board
		scene.size = Vector2(1280,720)
		(Engine.get_main_loop() as SceneTree).root.add_child(scene)
		scene.spawn("hero",Vector2i(0,1))
		scene.enter({"who":"advisor","at":[1,1]})
		settle(scene)
		var entered: bool = scene.present("advisor") and scene.actors.advisor.cell==Vector2i(1,1)
		scene.float_advisor_sprite(0.1)
		var grounded := not scene.advisor_sprite.visible
		scene.walk({"do":"walk","who":"advisor","to":[2,1]})
		settle(scene)
		var walked: bool = scene.actors.advisor.cell==Vector2i(2,1)
		scene.turn("advisor","hero")
		var faced: bool = scene.actors.advisor.facing==H.direction(Vector2i(2,1),Vector2i(0,1))
		var head := scene.top_of("advisor")
		scene.walk({"do":"leave","who":"advisor","to":[3,1]})
		settle(scene)
		var left: bool = not scene.present("advisor") and scene.actors.has("hero")
		scene.free()
		return entered and grounded and walked and faced and head.is_finite() and left)

func test_floating_advisor_unchanged() -> bool:
	var scene := Cutscene.new()
	scene.story = story()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	scene.spawn("hero",Vector2i(0,1))
	scene.float_advisor_sprite(0.1)
	var floating := scene.advisor_sprite.visible==(scene.advisor_sprite.texture!=null) and not scene.actors.has("advisor")
	scene.free()
	return floating

func test_stage_advisor_panel() -> bool:
	assert(Campaign.stage_advisor({})=="advisor" and Campaign.stage_advisor({"advisor":null})==null)
	assert(Campaign.stage_advisor({"advisor":"master_03"})=="master_03")
	for value: Variant in [null,"hero","advisor","master_03"]:
		assert(Campaign.panel_speaker(value))
	for value: Variant in ["narrator","nobody",3,{}]:
		assert(not Campaign.panel_speaker(value))
	var stage: Dictionary = Campaign.stages[0]
	var had := stage.has("advisor")
	var old: Variant = stage.get("advisor")
	stage.advisor = "nobody"
	var rejected := Campaign.validation_error().contains("advisor")
	var ui := Battle.new()
	ui.campaign = story()
	ui.campaign.selected = 0
	stage.advisor = "master_03"
	var named: bool = ui.panel_speaker()=="master_03" and ui.panel_name()==ui.campaign.speaker_name("master_03",ui.lang)
	stage.advisor = null
	var hidden: bool = ui.panel_speaker()==null
	if had:
		stage.advisor = old
	else:
		stage.erase("advisor")
	var usual: bool = ui.panel_speaker()=="advisor" and ui.panel_name()==ui.term("advisor") and Campaign.validation_error().is_empty()
	ui.campaign = null
	var free_battle: bool = ui.panel_speaker()=="advisor"
	ui.free()
	return rejected and named and hidden and usual and free_battle

func test_panel_art_for_other_speakers() -> bool:
	var campaign := story()
	assert(campaign.panel_art("advisor","warn")==Style.art(Style.config.advisor+"warn"))
	# master_00 has an avatar in the demo; no master_00_warn exists, so it falls back.
	assert(campaign.panel_art("master_00","warn")==Style.art("master_00","avatars"))
	return campaign.panel_art("hero","calm")==Style.art(campaign.art_id(),"avatars")

func test_portrait_variants() -> bool:
	var campaign := story()
	for good: String in ["worried","smile_2"]:
		assert(Campaign.portrait_variant(good))
	for bad: Variant in ["","Worried","../x","a b",3,"x".repeat(33)]:
		assert(not Campaign.portrait_variant(bad))
	# Missing variants fall back to the usual portrait without errors.
	assert(campaign.face_art("master_00","worried")==campaign.face_art("master_00"))
	assert(campaign.face_art("hero","worried")==campaign.face_art("hero"))
	assert(campaign.face_art("advisor","worried")==campaign.face_art("advisor"))
	assert(campaign.face_art("narrator","worried")==null)
	var rows := campaign.localized([{"speaker":"master_00","text":{"zh":"嗯","en":"Hm"},"portrait":"worried"}],"zh")
	return rows[0].portrait=="worried"

func test_portrait_variant_file_is_used() -> bool:
	var campaign := story()
	# A speaker named "master" with variant "01" reads master_01.png, proving the
	# lookup is <speaker>_<variant> with the usual portrait as the fallback.
	var used := campaign.face_art("master","01")==Style.art("master_01","portraits")
	var fallback := campaign.face_art("master","99")==Style.art("master","portraits")
	return used and fallback

const MOVE_TIP := {"zh":"……照你說的走就是了。","en":"...Fine. Move where you like."}
const FACE_TIP := {"zh":"……朝那邊。","en":"...Face that way."}

func campaign_battle(stage: int, data: Dictionary = {}) -> Battle:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui.campaign = story()
	ui.campaign.selected = stage
	ui.lang = "en"
	ui.resume_data = data
	var tree: SceneTree = Engine.get_main_loop()
	tree.root.add_child(ui)
	return ui

func test_stage_tips_override() -> bool:
	var tips: Dictionary = Style.terms.tips
	var stage: Dictionary = Campaign.stages[0]
	assert(not stage.has("tips") and MOVE_TIP.en!=tips.move.en)
	stage.tips = {"move":MOVE_TIP,"face":FACE_TIP}
	var valid := Campaign.validation_error().is_empty()
	var ui := campaign_battle(0)
	# Only the replaced keys change; list tips and other keys keep terms.json.
	var shown: bool = ui.tip("move")==MOVE_TIP.en and ui.tip("zoc")==tips.zoc.en and ui.tip_line("stats",1)==tips.stats.en[1]
	var badge: bool = ui.field.face_tip==FACE_TIP.en
	var data := Save.encode(ui.state)
	ui.free()
	ui = campaign_battle(0,data)
	var resumed: bool = ui.tip("move")==MOVE_TIP.en
	ui.free()
	# The demo has one stage, so a copy without tips stands in for another one.
	var plain := stage.duplicate(true)
	plain.erase("tips")
	Campaign.stages.append(plain)
	ui = campaign_battle(1)
	var other: bool = ui.tip("move")==tips.move.en and ui.field.face_tip==tips.face.en
	ui.campaign = null
	var free_battle: bool = ui.tip("move")==tips.move.en
	ui.free()
	Campaign.stages.pop_back()
	stage.erase("tips")
	return valid and shown and badge and resumed and other and free_battle and Campaign.validation_error().is_empty()

func test_stage_tips_validation() -> bool:
	var tips: Dictionary = Style.terms.tips
	var stats: Array = tips.stats.en.duplicate()
	var flow: Dictionary = {"zh":tips.flow.zh,"en":tips.flow.en.replace("%d","%s")}
	var cases := {
		"[]":"must be an object",
		{"nope":MOVE_TIP}:"nope is not a terms.json tip",
		{"move":{"zh":"走"}}:"move must have exactly the languages",
		{"move":{"zh":"走","en":"Go","ja":"行け"}}:"move must have exactly the languages",
		{"move":{"zh":"走","en":" "}}:"move.en must be nonempty text",
		{"stats":{"zh":tips.stats.zh,"en":stats.slice(1)}}:"stats.en must be a list of %d lines"%stats.size(),
		{"flow":flow}:"flow.en must keep the placeholders",
	}
	for value: Variant in cases:
		var tried: Variant = JSON.parse_string(value) if value is String else value
		var error := Campaign.tips_error(tried)
		assert(error.contains(cases[value]),"%s -> %s"%[value,error])
	assert(Campaign.tips_error({}).is_empty() and Campaign.tips_error({"move":MOVE_TIP}).is_empty())
	assert(Campaign.placeholders("%s 100%% %+d %.1f")==PackedStringArray(["%s","%+d","%.1f"]))
	var stage: Dictionary = Campaign.stages[0]
	stage.tips = {"nope":MOVE_TIP}
	var reported := Campaign.validation_error()
	stage.erase("tips")
	return reported.begins_with("campaign.json[0] "+stage.id+".tips key nope")

# Collects engine and script errors while a test runs.
class Errors extends Logger:
	var seen := PackedStringArray()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		seen.append("%s:%d %s %s %s"%[file,line,function,code,rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass

func staged_scene() -> Cutscene:
	var scene := Cutscene.new()
	scene.story = story()
	scene.board = battle().board
	scene.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	return scene

# Steps every running clip, then frees pieces that a vanish has let go.
func advance(scene: Cutscene, time: float) -> void:
	for tween: Tween in scene.clips.duplicate():
		if tween.is_valid():
			tween.custom_step(time)
	for piece: Node in scene.land.get_children():
		if piece.is_queued_for_deletion():
			piece.free()

# A figure removed while its motion, summon or walk still plays (a nowait beat,
# or a quick skip through the lines) must not be touched after it is freed.
func test_actor_removed_during_motion() -> bool:
	var scene := staged_scene()
	var errors := Errors.new()
	OS.add_logger(errors)
	scene.spawn("hero",Vector2i(0,1))
	scene.spawn("master_01",Vector2i(2,1))
	scene.spawn("earth_3",Vector2i(4,0))
	for motion: String in ["attack","cast","hit"]:
		scene.act({"who":"hero","motion":motion})
		advance(scene,1.0)
	scene.act({"who":"hero","motion":"attack"})
	scene.dismiss("hero")
	scene.summon({"who":"earth_1","by":"master_01","at":[3,1]})
	scene.dismiss("master_01")
	scene.walk({"do":"leave","who":"earth_3","to":[4,4]})
	advance(scene,0.2)
	scene.dismiss("earth_3")
	for i: int in 10:
		advance(scene,0.3)
	OS.remove_logger(errors)
	var gone: bool = scene.actors.keys()==["earth_1"] and scene.ghosts.is_empty() and scene.clips.is_empty()
	scene.free()
	assert(errors.seen.is_empty(),"\n".join(errors.seen))
	return gone

# Re-entering under the same ID while a nowait leave still walks must fade the
# old figure out and keep the new one where it entered.
func test_reenter_during_leave() -> bool:
	const SCRIPT := {"cast":{"hero":{"at":[0,1]}},"beats":[
		{"do":"leave","who":"hero","to":[2,1],"nowait":true},
		{"do":"enter","who":"hero","at":[3,1]}]}
	var scene := staged_scene()
	assert(SceneScript.check(SCRIPT,[],scene.board,Campaign.masters).is_empty())
	var errors := Errors.new()
	OS.add_logger(errors)
	var old: Node = scene.spawn("hero",Vector2i(0,1)).piece
	scene.perform(SCRIPT.beats[0])
	scene.perform(SCRIPT.beats[1])
	var fresh: Node3D = scene.actors.hero.piece
	for i: int in 12:
		advance(scene,0.3)
	OS.remove_logger(errors)
	var replaced: bool = not is_instance_valid(old) and scene.ghosts.is_empty() and scene.clips.is_empty()
	var standing: bool = scene.actors.hero.piece==fresh and scene.actors.hero.cell==Vector2i(3,1) and fresh.filter.a==1.0
	var only: bool = scene.land.get_children().filter(func(n: Node) -> bool: return n==fresh or n==old).size()==1
	scene.free()
	assert(errors.seen.is_empty(),"\n".join(errors.seen))
	return replaced and standing and only
