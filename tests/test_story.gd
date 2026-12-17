extends RefCounted

# Campaign story state from #61: flags, stage outcomes, requires and sets.
const Campaign = preload("../game/campaign.gd")
const Saves = preload("../game/saves.gd")

const FLAGS := {"guan_yu_with_cao":false,"zhang_fei_dead":false,"alliance":"none","defectors":0}

# Runs a test body with fake stages and flags, then restores the real ones.
func with_story(stages: Array, body: Callable) -> bool:
	var original_stages := Campaign.stages
	var original_flags := Campaign.flags
	Campaign.stages = stages
	Campaign.flags = FLAGS.duplicate()
	var ok: bool = body.call()
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	return ok

func stage(id: String, extra: Dictionary = {}) -> Dictionary:
	return {"id":id,"unlock_creatures":[]}.merged(extra)

# A story whose dialogue comes from a dictionary instead of the theme.
class ScriptedStory extends "res://game/campaign.gd":
	var talk: Dictionary = {}
	func dialogue(_index: int) -> Dictionary:
		return talk

func test_conditions_and_effects() -> bool:
	return with_story([stage("xuzhou"),stage("xiapi")],func() -> bool:
		for good: Dictionary in [{"flag":"zhang_fei_dead","is":true},{"flag":"defectors","is":2},
				{"outcome":"xuzhou","is":"lost"},{"not":{"flag":"alliance","is":"none"}},
				{"all":[{"flag":"defectors","is":0},{"any":[{"outcome":"xiapi","is":"won"},{"flag":"alliance","is":"none"}]}]}]:
			assert(Campaign.condition_error(good).is_empty())
		for bad: Variant in [{},[],{"flag":"missing","is":true},{"flag":"zhang_fei_dead","is":1},
				{"flag":"defectors","is":"2"},{"flag":"defectors","is":true},{"outcome":"nowhere","is":"won"},
				{"outcome":"xuzhou","is":"draw"},{"all":[]},{"not":{"flag":"x","is":1}},{"flag":"defectors"}]:
			assert(not Campaign.condition_error(bad).is_empty())
		var state := {}
		assert(Campaign.holds({"flag":"alliance","is":"none"},state))
		Campaign.apply(state,[{"flag":"alliance","to":"sun_liu"},{"flag":"defectors","to":2}])
		assert(state.flags=={"alliance":"sun_liu","defectors":2})
		assert(Campaign.holds({"all":[{"flag":"alliance","is":"sun_liu"},{"not":{"flag":"defectors","is":0}}]},state))
		# Back to the default: the save stops carrying it.
		Campaign.apply(state,[{"flag":"defectors","to":0}])
		assert(state.flags=={"alliance":"sun_liu"})
		assert(Campaign.sets_error([{"flag":"defectors","to":"many"}]).length()>0)
		assert(Campaign.sets_error([{"flag":"missing","to":true}]).length()>0)
		return Campaign.sets_error([{"flag":"zhang_fei_dead","to":true}]).is_empty())

func test_skipped_stage_stays_skipped() -> bool:
	return with_story([stage("xuzhou",{"on_win":{"sets":[{"flag":"guan_yu_with_cao","to":true}]}}),
			stage("baima",{"requires":{"flag":"guan_yu_with_cao","is":false}}),
			stage("xiapi")],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		assert(story.progress.next_id=="xuzhou" and not story.progress.has("skipped_ids"))
		story.complete(0)
		assert(story.progress.flags=={"guan_yu_with_cao":true} and story.progress.outcomes=={"xuzhou":"won"})
		assert(story.progress.skipped_ids==["baima"] and story.progress.next_id=="xiapi")
		assert(not story.available(1) and story.available(2) and story.selected==2)
		# The flag turning back does not bring the skipped stage back.
		Campaign.apply(story.progress,[{"flag":"guan_yu_with_cao","to":false}])
		story.complete(2)
		assert(story.progress.next_id=="" and story.progress.skipped_ids==["baima"])
		assert(Campaign.stage_index(story.progress.next_id)==3)
		return true)

func test_routes_follow_outcomes() -> bool:
	var won := {"outcome":"xuzhou","is":"won"}
	return with_story([stage("xuzhou"),stage("pursuit",{"requires":won}),
			stage("retreat",{"requires":{"not":won}}),stage("epilogue")],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		story.complete(0)
		assert(story.progress.next_id=="pursuit")
		story.complete(1)
		assert(story.progress.next_id=="epilogue" and story.progress.skipped_ids==["retreat"])
		# A story where the first battle was lost takes the other route.
		var other := Campaign.new()
		other.start("male","Liu","class_00")
		other.progress.cleared_ids = ["xuzhou"]
		other.progress.outcomes = {"xuzhou":"lost"}
		assert(Campaign.next_id(other.progress)=="retreat" and other.progress.skipped_ids==["pursuit"])
		return true)

func test_replay_changes_nothing() -> bool:
	return with_story([stage("xuzhou",{"on_win":{"sets":[{"flag":"defectors","to":1}]}}),stage("xiapi")],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		story.complete(0,[{"flag":"zhang_fei_dead","to":true}])
		assert(story.progress.flags=={"defectors":1,"zhang_fei_dead":true})
		Campaign.apply(story.progress,[{"flag":"defectors","to":5}])
		assert(story.select(0))
		story.complete(0,[{"flag":"alliance","to":"cao"}])
		return story.progress.flags=={"defectors":5,"zhang_fei_dead":true} and story.progress.outcomes=={"xuzhou":"won"})

func test_battle_sets_come_from_played_entries() -> bool:
	return with_story([stage("xuzhou")],func() -> bool:
		var story := ScriptedStory.new()
		story.talk = {"battle":[
			{"id":"fall","sets":[{"flag":"zhang_fei_dead","to":true}]},
			{"id":"talk"},
			{"id":"turn","sets":[{"flag":"alliance","to":"cao"}]}]}
		assert(story.battle_sets(0,["fall","talk"])==[{"flag":"zhang_fei_dead","to":true}])
		# A retry or reload starts with nothing fired, so nothing carries over.
		return story.battle_sets(0,[]).is_empty())

# The post dialogue of a first win already sees its outcome, on_win.sets and
# battle sets, though the save only gets them when the stage completes.
func test_post_dialogue_sees_the_win() -> bool:
	return with_story([stage("xuzhou",{"on_win":{"sets":[{"flag":"alliance","to":"sun_liu"}]}}),stage("xiapi")],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		var lines := [
			{"speaker":"hero","text":{"en":"mourn"},"requires":{"flag":"zhang_fei_dead","is":true}},
			{"speaker":"hero","text":{"en":"ally"},"requires":{"flag":"alliance","is":"sun_liu"}},
			{"speaker":"hero","text":{"en":"won"},"requires":{"outcome":"xuzhou","is":"won"}}]
		var fallen := [{"flag":"zhang_fei_dead","to":true}]
		assert(story.localized(lines,"en").is_empty())
		story.foresee(0,fallen)
		assert(story.localized(lines,"en").size()==3 and not story.progress.has("flags"))
		story.complete(0,fallen)
		assert(story.outlook.is_empty() and story.localized(lines,"en").size()==3)
		# A replay foresees nothing: its lines follow the story as it stands.
		Campaign.apply(story.progress,[{"flag":"zhang_fei_dead","to":false}])
		assert(story.select(0))
		story.foresee(0,fallen)
		return story.outlook.is_empty() and story.localized(lines,"en").size()==2)

func test_lines_entries_and_endings_follow_requires() -> bool:
	var ending := func(id: String, extra: Dictionary = {}) -> Dictionary:
		return {"id":id,"name":{"zh":id,"en":id},"lines":[{"speaker":"hero","text":{"zh":id,"en":id}}]}.merged(extra)
	return with_story([stage("xuzhou",{"endings":[ending.call("loyal"),
			ending.call("cao",{"requires":{"flag":"guan_yu_with_cao","is":true}})]})],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		var lines := [{"speaker":"hero","text":{"zh":"一","en":"one"}},
			{"speaker":"hero","text":{"zh":"二","en":"two"},"requires":{"flag":"zhang_fei_dead","is":true}}]
		assert(story.localized(lines,"en").size()==1 and story.localized(lines,"en",false).size()==2)
		assert(story.open_endings().map(func(row: Dictionary) -> String: return row.id)==["loyal"])
		Campaign.apply(story.progress,[{"flag":"zhang_fei_dead","to":true},{"flag":"guan_yu_with_cao","to":true}])
		assert(story.localized(lines,"en").size()==2 and story.open_endings().size()==2)
		var teams: Array = [{"units":[]},{"units":[],"requires":{"flag":"zhang_fei_dead","is":false}}]
		return teams.filter(story.allows).size()==1)

func test_story_saves() -> bool:
	return with_story([stage("xuzhou",{"on_win":{"sets":[{"flag":"alliance","to":"sun_liu"}]}}),
			stage("baima",{"requires":{"flag":"alliance","is":"none"}}),stage("xiapi")],func() -> bool:
		var story := Campaign.new()
		story.start("male","Liu","class_00")
		story.complete(0)
		var data := {"progress":story.progress,"stage":story.selected}
		var encoded := Saves.pack(data)
		assert(Saves.unpack("auto",encoded)==data)
		var record: Dictionary = JSON.parse_string(encoded)
		# A flag the theme dropped is ignored; a wrong outcome or skip is rejected.
		record.payload.progress.flags.retired = true
		var loaded := Saves.unpack("auto",JSON.stringify(record))
		assert(loaded.progress.flags=={"alliance":"sun_liu"})
		for change: Dictionary in [{"outcomes":{"xuzhou":"draw"}},{"outcomes":{"nowhere":"won"}},
				{"skipped_ids":["xuzhou"]},{"skipped_ids":"baima"},{"flags":[]}]:
			var broken: Dictionary = JSON.parse_string(encoded)
			broken.payload.progress.merge(change,true)
			assert(Saves.unpack("auto",JSON.stringify(broken)).is_empty())
		# A save from before story.json loads as before.
		var plain: Dictionary = JSON.parse_string(encoded)
		for key: String in ["flags","outcomes","skipped_ids"]:
			plain.payload.progress.erase(key)
		plain.payload.progress.next_id = "baima"
		plain.payload.stage_id = "baima"
		return Saves.unpack("auto",JSON.stringify(plain)).progress.next_id=="baima")

func test_startup_checks() -> bool:
	var cases := [
		[{"requires":{"flag":"missing","is":true}},"requires"],
		[{"requires":{"outcome":"nowhere","is":"won"}},"unknown stage"],
		[{"on_win":{"sets":[{"flag":"defectors","to":"two"}]}},"on_win"],
		[{"on_win":[]},"on_win"]]
	var original_stages := Campaign.stages
	var original_flags := Campaign.flags
	Campaign.flags = FLAGS.duplicate()
	var real: Dictionary = original_stages[0].duplicate(true)
	for row: Array in cases:
		Campaign.stages = [real.merged(row[0],true)]
		var problem := Campaign.validation_error()
		assert(problem.contains(row[1]),problem)
	Campaign.stages = [real]
	var clean := Campaign.validation_error()
	Campaign.stages = original_stages
	Campaign.flags = original_flags
	return clean.is_empty()
