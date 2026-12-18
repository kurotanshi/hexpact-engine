extends "fixture.gd"

# Creatures and collectibles unlocked by lines, options and battle dialogue (#86).
const Main = preload("../game/main.gd")
const Campaign = Main.Campaign
const Battle = Main.Battle
const Saves = Main.Saves
const Cutscene = preload("../game/cutscene/cutscene.gd")

class ScriptedStory extends "res://game/campaign.gd":
	var talk: Dictionary = {}
	func dialogue(_index: int) -> Dictionary:
		return talk

class UnlockGame extends "res://game/main.gd":
	func configure_window() -> void:
		pass

	func autosave() -> void:
		pass

class TestBattle extends Battle:
	func animate_move(_event: Dictionary) -> void:
		pass

	func animate(_old: State, _events: Array, _area: Array[Vector2i] = []) -> void:
		field.state = state

class BattleStory extends "res://game/campaign.gd":
	var talk: Dictionary = {}
	func dialogue(_index: int) -> Dictionary:
		return talk

func words(en: String) -> Dictionary:
	return {"zh":en,"en":en}

func seal(creature: String) -> Dictionary:
	return {"creature":creature,"image":"icon_earth","name":words("Seal "+creature),"description":words("A seal.")}

func say(en: String, unlocks: Dictionary = {}) -> Dictionary:
	var line := {"speaker":"hero","text":words(en)}
	if not unlocks.is_empty():
		line.unlocks = unlocks
	return line

# The demo campaign with one story-only collectible beside a stage's own.
func with_catalog(body: Callable) -> bool:
	var original_stages := Campaign.stages
	var original_items: Variant = Campaign.story_collectibles
	Campaign.stages = [original_stages[0].merged({"collectibles":[seal("earth_5")]},true)]
	Campaign.story_collectibles = [seal("earth_3")]
	var ok: bool = body.call()
	Campaign.stages = original_stages
	Campaign.story_collectibles = original_items
	return ok

func story() -> ScriptedStory:
	var result := ScriptedStory.new()
	result.start("male","Liu","class_00")
	result.progress.unlocked = ["earth_1"]
	return result

func test_unlocks_checks() -> bool:
	return with_catalog(func() -> bool:
		assert(Campaign.unlocks_error({"creatures":["fire_1"],"collectibles":["earth_3","earth_5"],"notice":true}).is_empty())
		for bad: Variant in ["x",{},{"creatures":[]},{"creatures":"fire_1"},{"creatures":["unknown"]},{"creatures":["fire_1","fire_1"]},
				{"collectibles":["earth_1"]},{"creatures":["fire_1"],"notice":1},{"creatures":["fire_1"],"gives":[]}]:
			assert(not Campaign.unlocks_error(bad).is_empty(),str(bad))
		# A named kind can't be summoned, so the story can't unlock it either.
		var officer: Dictionary = B.creatures["earth_4"].duplicate(true)
		officer.named = true
		B.creatures["officer_test"] = officer
		var named := Campaign.unlocks_error({"creatures":["officer_test"]})
		B.creatures.erase("officer_test")
		assert("named" in named,named)
		assert(Campaign.validation_error().is_empty(),Campaign.validation_error())
		# A story collectible can't reuse a stage's, and must be a proper record.
		Campaign.story_collectibles = [seal("earth_5")]
		assert("collectibles.json" in Campaign.validation_error())
		Campaign.story_collectibles = {"creature":"earth_3"}
		assert("collectibles.json" in Campaign.validation_error())
		Campaign.story_collectibles = [seal("earth_3")]
		# Options take unlocks too; battle lines must put them on the entry.
		var choice := [{"text":words("Take it"),"unlocks":{"creatures":["unknown"]}}]
		return "unlocks" in Campaign.choices_error(choice))

func test_unlock_is_immediate_and_once() -> bool:
	return with_catalog(func() -> bool:
		var record := story()
		var heard := []
		record.unlocked.connect(func(creatures: Array, items: Array) -> void: heard.append([creatures,items.map(func(i: Dictionary) -> String: return i.creature)]))
		var gained := record.unlock({"creatures":["fire_1"],"collectibles":["earth_3"]})
		assert(gained.creatures==["fire_1"] and gained.collectibles.size()==1 and record.progress.unlocked==["earth_1","fire_1"])
		assert(record.progress.collected=={"earth_3":"ford"} and record.owns("earth_3") and record.collection()[0].stage.en=="Reedwater Ford")
		# Again, as on a retry or a replay: nothing new and no signal.
		gained = record.unlock({"creatures":["fire_1"],"collectibles":["earth_3"]})
		assert(gained.creatures.is_empty() and gained.collectibles.is_empty() and heard==[[["fire_1"],["earth_3"]]])
		# A stage's own collectible taken early is not counted twice when cleared.
		record.unlock({"collectibles":["earth_5"]})
		record.complete(0)
		var ids: Array = record.collection().map(func(i: Dictionary) -> String: return i.creature)
		assert(ids.size()==2 and "earth_3" in ids and "earth_5" in ids)
		# The save keeps what the story gave.
		var back: Dictionary = Saves.unpack("auto",Saves.pack({"progress":record.progress,"stage":record.selected}))
		assert(back.progress.collected=={"earth_3":"ford","earth_5":"ford"} and "fire_1" in back.progress.unlocked)
		# A collectible the theme dropped is ignored on load.
		record.progress.collected["gone"] = "ford"
		back = Saves.unpack("auto",Saves.pack({"progress":record.progress,"stage":record.selected}))
		return back.progress.collected.size()==2)

func test_notice_follows_the_setting() -> bool:
	return with_catalog(func() -> bool:
		var record := story()
		var gained := record.unlock({"collectibles":["earth_3"]})
		var quiet: bool = record.notice({"collectibles":["earth_3"]},gained,"en").is_empty()
		var shown := record.notice({"collectibles":["earth_3"],"notice":true},gained,"en")
		var saved: Variant = Campaign.Style.Pack.config.get("unlock_notice")
		Campaign.Style.Pack.config.unlock_notice = true
		var themed := record.notice({"collectibles":["earth_3"]},gained,"en")
		var off := record.notice({"collectibles":["earth_3"],"notice":false},gained,"en")
		if saved==null:
			Campaign.Style.Pack.config.erase("unlock_notice")
		else:
			Campaign.Style.Pack.config.unlock_notice = saved
		return quiet and "Seal earth_3" in shown and themed==shown and off.is_empty())

func game_with(talk: Dictionary) -> UnlockGame:
	var game := UnlockGame.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(game)
	game.prefs.lang = "en"
	var record := story()
	record.talk = talk
	game.story = record
	game.stages()
	return game

# The dialogue page gives a line's unlocks when it shows, skipped lines included.
func test_dialogue_page_unlocks() -> bool:
	return with_catalog(func() -> bool:
		var game := game_with({"post":[say("Take this.",{"creatures":["fire_1"],"notice":true}),say("And this.",{"creatures":["water_1"]}),
			say("Later.",{"collectibles":["earth_3"]}),say("Off we go.")]})
		game.dialogue("post")
		var first: bool = game.story.progress.unlocked==["earth_1","fire_1"] and game.lines[0].notice.contains(game.menu.creatures.fire_1.name.en)
		game.advance()
		var second: bool = "water_1" in game.story.progress.unlocked and not game.lines[1].has("notice")
		# Skipping to the end still gives the rest; a replay gives nothing twice.
		game.advance(true)
		var skipped: bool = game.story.owns("earth_3") and game.page=="stages"
		game.select_stage(0)
		game.dialogue("post")
		var once: bool = game.story.progress.unlocked==["earth_1","fire_1","water_1"] and game.story.collection().size()==2
		game.free()
		return first and second and skipped and once)

# A later stage's reward that the story gave early keeps the stage it came from.
func test_story_gift_keeps_its_stage() -> bool:
	var original := Campaign.stages
	Campaign.stages = [original[0],{"id":"yard","name":words("Yard"),"opponent_id":"master_01","unlock_creatures":[],"collectibles":[seal("earth_5")]}]
	var record := story()
	record.unlock({"collectibles":["earth_5"]},0)
	record.progress.cleared_ids = ["ford","yard"]
	var items := record.collection()
	Campaign.stages = original
	return items.size()==1 and items[0].creature=="earth_5" and items[0].stage.en=="Reedwater Ford"

# An option's unlocks come when it is picked; with a notice the line waits.
func test_option_unlocks() -> bool:
	return with_catalog(func() -> bool:
		var line := say("Which one?")
		line.choices = [{"text":words("The seal"),"unlocks":{"collectibles":["earth_3"],"notice":true}},{"text":words("Nothing")}]
		var game := game_with({"post":[line,say("Done.")]})
		game.page = "dialogue"
		game.phase = "post"
		game.lines = game.story.lines(0,"post","en")
		game.index = 0
		game.choose(0)
		var held: bool = game.index==0 and game.lines[0].has("notice") and game.story.owns("earth_3") and not game.choosing()
		game.advance()
		var moved: bool = game.index==1
		game.free()
		return held and moved)

# A line's own notice shows while its options wait, and an option's joins it.
func test_line_notice_stays_with_its_options() -> bool:
	return with_catalog(func() -> bool:
		var line := say("Which one?",{"creatures":["fire_1"],"notice":true})
		line.choices = [{"text":words("The seal"),"unlocks":{"collectibles":["earth_3"],"notice":true}},{"text":words("Nothing")}]
		var game := game_with({"post":[line,say("Done.")]})
		game.dialogue("post")
		var waiting: bool = game.choosing() and game.lines[0].has("notice")
		game.choose(0)
		var notice: String = game.lines[0].notice
		var both: bool = game.index==0 and notice.contains(game.menu.creatures.fire_1.name.en) and notice.contains("Seal earth_3")
		# Each heading once: the option's gains join the line's.
		var heading: String = Campaign.Style.terms.unlocked.en
		var gained := game.story.option_notice({"creatures":["earth_3"]},{"creatures":["earth_5"],"notice":true},{"creatures":["earth_5"],"collectibles":[]},"en")
		both = both and gained.count(heading)==1 and gained.contains(" / ")
		game.free()
		return waiting and both)

func test_cutscene_unlocks() -> bool:
	return with_catalog(func() -> bool:
		var scene := Cutscene.new()
		scene.board = battle().board
		scene.size = Vector2(1280,720)
		(Engine.get_main_loop() as SceneTree).root.add_child(scene)
		scene.story = story()
		scene.phase = "pre"
		scene.lang = "en"
		scene.lines = [say("Take this.",{"creatures":["fire_1"],"notice":true}),say("Hidden.",{"creatures":["sky_1"]}),say("And the seal.",{"collectibles":["earth_3"]})]
		scene.lines[1].requires = {"outcome":"ford","is":"won"}
		scene.scene = {"beats":[{"do":"say","line":0},{"do":"say","line":1},{"do":"say","line":2}]}
		scene.say({"do":"say","line":0})
		var said: bool = scene.story.progress.unlocked==["earth_1","fire_1"] and scene.line.has("notice")
		# Skipping out gives what the rest would have said, not lines that are left out.
		scene.beat_at = 1
		scene.close_scene()
		var rest: bool = scene.story.owns("earth_3") and "sky_1" not in scene.story.progress.unlocked
		scene.free()
		return said and rest)

func test_battle_dialogue_unlocks() -> bool:
	return with_catalog(func() -> bool:
		var talk: Dictionary = Campaign.Style.Pack.json_at("res://tests/extended/dialogue/ford.json")
		for entry: Dictionary in talk.battle:
			if entry.id=="hp_low":
				entry.unlocks = {"creatures":["fire_1"],"notice":true}
		var ui := TestBattle.new()
		ui.size = Vector2(1280,720)
		var record := BattleStory.new()
		record.talk = talk
		record.start("female","Iris","class_04")
		record.progress.unlocked = ["earth_1"]
		ui.campaign = record
		ui.lang = "en"
		(Engine.get_main_loop() as SceneTree).root.add_child(ui)
		ui.cpu = [false,false]
		ui.state.units[1].hp = 3
		ui.play_dialogue([])
		var ok: bool = ui.fired==["hp_low"] and "fire_1" in record.progress.unlocked and ui.exchange[0].has("notice")
		ui.free()
		return ok)
