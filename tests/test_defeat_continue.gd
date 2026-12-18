extends "fixture.gd"

# A loss that moves the story on, and the defeat page's offers (#54).
const Campaign = preload("../game/campaign.gd")
const Saves = preload("../game/saves.gd")
const Battle = preload("../game/battle/battle.gd")

class ScriptedStory extends "res://game/campaign.gd":
	var talk: Dictionary = {}
	func dialogue(_index: int) -> Dictionary:
		return talk

class LossGame extends "res://game/main.gd":
	var saved := ""

	func configure_window() -> void:
		pass

	func autosave() -> void:
		saved = Saves.pack(payload())

func words(en: String) -> Dictionary:
	return {"zh":en,"en":en}

func seal(creature: String) -> Dictionary:
	return {"creature":creature,"image":"icon_earth","name":words("Seal"),"description":words("A seal.")}

# Three stages: the ridge's loss leads to the camp, its win to the feast.
var original_stages: Array
var original_flags: Dictionary

func with_stages(on_defeat: Dictionary, body: Callable, on_win: Dictionary = {}) -> bool:
	original_stages = Campaign.stages
	original_flags = Campaign.flags
	var ridge := {"id":"ridge","name":words("Ridge"),"opponent_id":"master_01","victory_condition":words("Win"),"unlock_creatures":["earth_3"],"collectibles":[seal("earth_5")],"on_defeat":on_defeat}
	if not on_win.is_empty():
		ridge.on_win = on_win
	Campaign.stages = [ridge,
		{"id":"camp","unlock_creatures":[],"requires":{"outcome":"ridge","is":"lost"}},
		{"id":"feast","unlock_creatures":[],"requires":{"outcome":"ridge","is":"won"}}]
	Campaign.flags = {"fled":false,"stood":false}
	var ok: bool = body.call()
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	return ok

func test_on_defeat_checks() -> bool:
	var original := Campaign.stages
	var original_flags := Campaign.flags
	var stage: Dictionary = original[0].merged({"collectibles":[seal("earth_5")]},true)
	Campaign.flags = {"fled":false}
	var good := {"continue":true,"must_lose":true,"retry":true,"sets":[{"flag":"fled","to":true}],
		"unlock_creatures":["earth_3"],"collectibles":[seal("earth_5")],"easier":{"opponent_adjustment":5}}
	Campaign.stages = [stage.merged({"on_defeat":good},true)]
	assert(Campaign.validation_error().is_empty(),Campaign.validation_error())
	for bad: Variant in ["yes",{"defeat":true},{"continue":"yes"},{"must_lose":true},{"sets":[]},{"retry":1},
			{"continue":true,"sets":[{"flag":"missing","to":true}]},{"continue":true,"unlock_creatures":["unknown"]},
			{"continue":true,"collectibles":[{}]},{"continue":true,"collectibles":[seal("earth_1"),seal("earth_1")]},
			{"easier":{}},{"easier":{"speed":1}},{"easier":{"player_adjustment":40}},{"easier":{"player_adjustment":1.5}}]:
		Campaign.stages = [stage.merged({"on_defeat":bad},true)]
		assert("on_defeat" in Campaign.validation_error(),str(bad))
	Campaign.stages = original
	Campaign.flags = original_flags
	return Campaign.validation_error().is_empty()

func test_defeat_offers() -> bool:
	var cases := [[{},["retry"]],[{"retry":false},[]],[{"easier":{"opponent_adjustment":1}},["retry","easier"]],
		[{"continue":true},["continue"]],[{"continue":true,"retry":true,"easier":{"player_adjustment":30}},["continue","retry","easier"]]]
	for row: Array in cases:
		var ok := with_stages(row[0],func() -> bool: return Campaign.defeat_offers(0)==Array(row[1],TYPE_STRING,"",null))
		assert(ok,str(row))
	return true

func test_loss_moves_story_on() -> bool:
	return with_stages({"continue":true,"sets":[{"flag":"fled","to":true}],"unlock_creatures":["water_1"]},func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		story.progress.unlocked = ["earth_1"]
		story.choose("pre",[{"flag":"stood","to":true}])
		story.foresee(0,[],true)
		assert(story.view().outcomes.ridge=="lost" and story.view().flags.fled and not story.progress.has("outcomes"))
		var added := story.complete(0,[],true)
		# The loss gives on_defeat's rewards, not the win's, and its sets.
		assert(added==["water_1"] and "earth_3" not in story.progress.unlocked and story.collection().is_empty())
		assert(story.progress.cleared_ids==["ridge"] and story.progress.outcomes=={"ridge":"lost"})
		assert(story.progress.flags=={"fled":true,"stood":true} and story.progress.next_id=="camp")
		# The save keeps the loss.
		var back: Dictionary = Saves.unpack("auto",Saves.pack({"progress":story.progress,"stage":story.selected}))
		assert(back.progress.outcomes=={"ridge":"lost"} and back.progress.cleared_ids==["ridge"])
		story.complete(1)
		# The branch for a win is skipped for good.
		return story.progress.next_id=="" and story.progress.skipped_ids==["feast"])

func test_defeat_collectibles() -> bool:
	return with_stages({"continue":true,"collectibles":[seal("earth_5")]},func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		story.complete(0,[],true)
		return story.collection().size()==1 and story.collection()[0].creature=="earth_5")

func test_easier_adjustment() -> bool:
	return with_stages({"easier":{"opponent_adjustment":3}},func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		var stage: Dictionary = Campaign.stages[0].merged({"opponent_adjustment":20,"player_adjustment":12},true)
		var plain: bool = story.adjustment(stage,"opponent_adjustment")==20 and story.adjustment(stage,"player_adjustment")==12
		story.easier = true
		var eased: bool = story.adjustment(stage,"opponent_adjustment")==3 and story.adjustment(stage,"player_adjustment")==12
		story.complete(0)
		return plain and eased and not story.easier and story.adjustment(Campaign.stages[1],"opponent_adjustment")==Battle.B.tuning.adjustment)

func game_with(talk: Dictionary) -> LossGame:
	var game := LossGame.new()
	# The game checks the real campaign as it starts.
	var stages := Campaign.stages
	var flags := Campaign.flags
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	(Engine.get_main_loop() as SceneTree).root.add_child(game)
	Campaign.stages = stages
	Campaign.flags = flags
	game.prefs.lang = "en"
	var story := ScriptedStory.new()
	story.start("male","Liu","class_00")
	story.talk = talk
	game.story = story
	game.stages()
	return game

func lose(game: LossGame, won: bool = false) -> void:
	game.battle = Battle.new()
	game.result(won)

const TALK := {"defeat":[{"speaker":"hero","text":{"zh":"We fall back.","en":"We fall back."}}],
	"post_defeat":[{"speaker":"hero","text":{"zh":"The road goes on.","en":"The road goes on."}}]}

# With nothing to choose, a loss plays post_defeat and the story moves on.
func test_loss_continues_without_a_page() -> bool:
	return with_stages({"continue":true},func() -> bool:
		var game := game_with(TALK.duplicate(true))
		game.story.choose("pre",[{"flag":"stood","to":true}])
		lose(game)
		var playing: bool = game.phase=="post_defeat" and game.lines[0].text=="The road goes on."
		game.advance()
		var moved: bool = game.page=="stages" and game.story.progress.outcomes=={"ridge":"lost"} \
			and game.story.progress.flags=={"stood":true} and game.story.progress.next_id=="camp" and not game.saved.is_empty()
		# Without post_defeat, the defeat lines play instead.
		game.story.select(0)
		game.story.progress.next_id = "ridge"
		game.story.progress.cleared_ids.clear()
		game.story.talk = {"defeat":TALK.defeat.duplicate(true)}
		lose(game)
		var fallback: bool = game.phase=="defeat" and game.lines[0].text=="We fall back."
		game.advance()
		fallback = fallback and game.page=="stages" and game.story.progress.cleared_ids==["ridge"]
		game.free()
		return playing and moved and fallback)

# With a retry on offer, the defeat page asks first.
func test_defeat_page_offers() -> bool:
	return with_stages({"continue":true,"retry":true,"easier":{"opponent_adjustment":2}},func() -> bool:
		var game := game_with(TALK.duplicate(true))
		game.story.choose("pre",[{"flag":"stood","to":true}])
		lose(game)
		game.advance()
		var asking: bool = game.page=="defeat" and game.story.progress.cleared_ids.is_empty() and game.story.chosen_before.size()==1
		game.retry(true)
		var easier: bool = game.story.easier and game.phase=="pre" and game.story.chosen_before.is_empty()
		game.story.choose("pre",[{"flag":"stood","to":true}])
		lose(game)
		game.advance()
		game.continue_lost()
		var playing: bool = game.phase=="post_defeat"
		game.advance()
		var moved: bool = game.page=="stages" and not game.story.easier and game.story.progress.flags=={"stood":true}
		# Without post_defeat, continuing from the page clears at once.
		game.story.select(0)
		game.story.progress.next_id = "ridge"
		game.story.progress.cleared_ids.clear()
		game.story.talk = {"defeat":TALK.defeat.duplicate(true)}
		lose(game)
		game.advance()
		game.continue_lost()
		var direct: bool = game.page=="stages" and game.story.progress.cleared_ids==["ridge"]
		game.free()
		return asking and easier and playing and moved and direct)

# An ordinary stage still goes back to the defeat page, and nothing changes.
func test_ordinary_loss_unchanged() -> bool:
	return with_stages({},func() -> bool:
		var game := game_with(TALK.duplicate(true))
		game.story.choose("pre",[{"flag":"stood","to":true}])
		lose(game)
		var defeat: bool = game.phase=="defeat" and game.story.chosen_before.is_empty()
		game.advance()
		var page: bool = game.page=="defeat" and game.story.progress.cleared_ids.is_empty() and not game.story.progress.has("outcomes")
		game.back()
		var back: bool = game.page=="stages" and game.story.progress.next_id=="ridge"
		game.free()
		return defeat and page and back)

# A must-lose stage plays a win as the scripted loss, without on_win.
func test_must_lose_win_plays_the_loss() -> bool:
	var body := func() -> bool:
		var game := game_with(TALK.duplicate(true))
		lose(game,true)
		var playing: bool = game.phase=="post_defeat"
		game.advance()
		var moved: bool = game.story.progress.outcomes=={"ridge":"lost"} and game.story.progress.flags=={"fled":true} \
			and game.story.progress.next_id=="camp"
		game.free()
		return playing and moved
	return with_stages({"continue":true,"must_lose":true,"sets":[{"flag":"fled","to":true}]},body,{"sets":[{"flag":"stood","to":true}]})

# The defeat page shows each offer as a button, beside going back.
func test_defeat_page_draws_offers() -> bool:
	original_stages = Campaign.stages
	original_flags = Campaign.flags
	Campaign.stages = [{"id":"ridge","name":words("Ridge"),"opponent_id":"master_01","victory_condition":words("Win"),"unlock_creatures":[],
		"on_defeat":{"continue":true,"retry":true,"easier":{"opponent_adjustment":2}}},{"id":"camp","unlock_creatures":[]}]
	Campaign.flags = {}
	var game := game_with({})
	game.size = Vector2(1280,720)
	lose(game)
	game.advance()
	var shown: bool = game.page=="defeat"
	game.menu.queue_redraw()
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	await tree.process_frame
	var hints: Array = game.menu.zones.map(func(zone: Dictionary) -> String: return zone.hint)
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	game.free()
	var terms: Dictionary = Battle.Style.terms
	return shown and terms.continue_story.en in hints and terms.retry.en in hints and terms.easier_retry.en in hints and terms.back.en in hints
