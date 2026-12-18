extends "fixture.gd"

# Dialogue choices that set story flags (#81).
const Campaign = preload("../game/campaign.gd")
const Main = preload("../game/main.gd")
const Audio = preload("../game/audio.gd")
const Cutscene = preload("../game/cutscene/cutscene.gd")

const FLAGS := {"spared_guard":false,"met_captain":false,"road":"none"}

class ScriptedStory extends "res://game/campaign.gd":
	var talk: Dictionary = {}
	func dialogue(_index: int) -> Dictionary:
		return talk

func with_story(body: Callable) -> bool:
	var original_stages := Campaign.stages
	var original_flags := Campaign.flags
	Campaign.stages = [{"id":"gate","unlock_creatures":[],"on_win":{"sets":[{"flag":"road","to":"river"}]}},{"id":"keep","unlock_creatures":[]}]
	Campaign.flags = FLAGS.duplicate()
	var ok: bool = body.call()
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	return ok

func words(en: String) -> Dictionary:
	return {"zh":en,"en":en}

func spare_line() -> Dictionary:
	return {"speaker":"hero","text":words("What now?"),"choices":[
		{"text":words("Let him go"),"sets":[{"flag":"spared_guard","to":true}]},
		{"text":words("Hand him over"),"sets":[{"flag":"spared_guard","to":false}],"requires":{"flag":"met_captain","is":true}},
		{"text":words("Take the mountain road"),"sets":[{"flag":"road","to":"mountain"}]}]}

func scripted() -> ScriptedStory:
	var story := ScriptedStory.new()
	story.start("male","Liu","class_00")
	story.talk = {"pre":[spare_line(),
		{"speaker":"hero","text":words("Go home."),"requires":{"flag":"spared_guard","is":true}},
		{"speaker":"hero","text":words("Guards!"),"requires":{"flag":"spared_guard","is":false}}],
		"post":[{"speaker":"hero","text":words("Which way?"),"choices":[
			{"text":words("Mountain"),"sets":[{"flag":"road","to":"mountain"}]},{"text":words("River")}]}]}
	return story

func test_choice_checks() -> bool:
	return with_story(func() -> bool:
		assert(Campaign.choices_error(spare_line().choices).is_empty())
		for bad: Variant in [[],{"text":words("x")},[{"text":{"zh":"走"}}],[{"text":words("x"),"sets":[{"flag":"missing","to":true}]}],
				[{"text":words("x"),"sets":[{"flag":"spared_guard","to":1}]}],[{"text":words("x"),"requires":{"flag":"missing","is":true}}],
				[{"text":words("x"),"requires":{"flag":"met_captain","is":true}}]]:
			assert(not Campaign.choices_error(bad).is_empty(),str(bad))
		return true)

func test_pre_choice_counts_when_won() -> bool:
	return with_story(func() -> bool:
		var story := scripted()
		var lines := story.lines(0,"pre","en")
		# The option that needs the captain stays hidden; later lines wait on the pick.
		assert(lines.size()==2 and lines[0].choices.map(func(o: Dictionary) -> String: return o.text)==["Let him go","Take the mountain road"])
		story.choose("pre",lines[0].choices[0].sets)
		var after := story.lines(0,"pre","en",1)
		assert(after.size()==1 and after[0].text=="Go home." and not story.progress.has("flags"))
		# A loss or a retry drops it.
		story.forget_choices()
		assert(story.lines(0,"pre","en",1)[0].text=="Guards!")
		# A win keeps it; the pick comes after on_win.sets, so a choice wins over them.
		story.choose("pre",[{"flag":"spared_guard","to":true},{"flag":"road","to":"mountain"}])
		story.foresee(0,[])
		assert(story.view().flags=={"spared_guard":true,"road":"mountain"} and not story.progress.has("flags"))
		story.choose("post",[{"flag":"met_captain","to":true}])
		assert(story.allows({"requires":{"flag":"met_captain","is":true}}))
		story.complete(0)
		assert(story.progress.flags=={"spared_guard":true,"road":"mountain","met_captain":true})
		assert(story.chosen_before.is_empty() and story.chosen_after.is_empty())
		# A replay shows the choice but changes nothing.
		assert(story.select(0))
		story.choose("pre",[{"flag":"spared_guard","to":false}])
		assert(story.lines(0,"pre","en",1)[0].text=="Guards!")
		story.complete(0)
		return story.progress.flags=={"spared_guard":true,"road":"mountain","met_captain":true})

# The acceptance story: a pre-battle choice changes a later stage's line, and a
# post-battle choice picks which of two endings is offered.
func test_choices_steer_later_stages_and_endings() -> bool:
	var ending := func(id: String, road: String) -> Dictionary:
		return {"id":id,"name":words(id),"lines":[{"speaker":"hero","text":words(id)}],"requires":{"flag":"road","is":road}}
	return with_story(func() -> bool:
		Campaign.stages[1]["endings"] = [ending.call("peaks","mountain"),ending.call("delta","river")]
		var story := scripted()
		story.talk["later"] = [{"speaker":"hero","text":words("Thanks for sparing me."),"requires":{"flag":"spared_guard","is":true}},
			{"speaker":"hero","text":words("You again.")}]
		story.choose("pre",[{"flag":"spared_guard","to":true}])
		story.foresee(0,[])
		story.complete(0)
		assert(story.selected==1 and story.localized(story.talk.later,"en")[0].text=="Thanks for sparing me.")
		# Without the pick the guard's line stays out.
		var other := scripted()
		other.complete(0)
		assert(other.localized(story.talk["later"],"en").size()==1)
		story.foresee(1,[])
		story.choose("post",[{"flag":"road","to":"mountain"}])
		story.complete(1)
		return story.open_endings().map(func(e: Dictionary) -> String: return e.id)==["peaks"] \
			and other.open_endings().map(func(e: Dictionary) -> String: return e.id)==["delta"])

func test_dialogue_page_waits_for_a_choice() -> bool:
	return with_story(func() -> bool:
		var main := Main.new()
		main.add_child(main.menu)
		main.audio = Audio.new()
		main.add_child(main.audio)
		main.story = scripted()
		main.page = "dialogue"
		main.phase = "pre"
		main.lines = main.story.lines(0,"pre","en")
		main.index = 0
		# Neither advancing nor skipping passes a choice.
		main.advance()
		main.advance(true)
		var held: bool = main.index==0 and main.choosing()
		main.move_choice(1)
		main.move_choice(1)
		var wraps: bool = main.choice_focus==0
		main.choose(main.choice_focus)
		var picked: bool = main.lines[0].picked=="Let him go" and main.index==1 and main.lines[1].text=="Go home." and main.lines.size()==2
		var kept: bool = main.story.chosen_before==[{"flag":"spared_guard","to":true}]
		# Skipping stops at the next choice.
		main.phase = "post"
		main.lines = main.story.lines(0,"post","en")
		main.lines.push_front({"speaker":"hero","text":"Before."})
		main.index = 0
		main.advance(true)
		var stopped: bool = main.index==1 and main.choosing()
		main.free()
		return held and wraps and picked and kept and stopped)

func test_cutscene_waits_for_a_choice() -> bool:
	return with_story(func() -> bool:
		var scene := Cutscene.new()
		scene.board = battle().board
		scene.size = Vector2(1280,720)
		(Engine.get_main_loop() as SceneTree).root.add_child(scene)
		scene.story = scripted()
		scene.phase = "pre"
		scene.lang = "en"
		scene.lines = scene.story.talk.pre
		scene.scene = {"beats":[{"do":"say","line":0},{"do":"say","line":1},{"do":"say","line":2}]}
		scene.say({"do":"say","line":0})
		var asking: bool = scene.choices.size()==2 and scene.waiting
		# Auto play, fast forward and skip all wait at the choice.
		scene.auto = true
		scene.fast = true
		scene._process(5.0)
		scene.skip()
		scene.next()
		var held: bool = scene.choices.size()==2 and not scene.done
		scene.fast = false
		scene.apply_speed()
		scene.choose(1)
		var picked: bool = scene.choices.is_empty() and scene.history.back().picked=="Take the mountain road"
		var kept: bool = scene.story.chosen_before==[{"flag":"road","to":"mountain"}]
		# The line after follows the pick; with no choice ahead, skip ends the scene.
		scene.beat_at = 1
		var none_ahead: bool = not scene.choice_ahead()
		scene.beat_at = 0
		var ahead: bool = scene.choice_ahead()
		scene.free()
		return asking and held and picked and kept and none_ahead and ahead)
