extends RefCounted

const Cues = preload("../game/audio_cues.gd")

func test_rate_limit() -> bool:
	var limiter := Cues.new()
	assert(limiter.allow("ui_hover",0))
	assert(not limiter.allow("ui_hover",119))
	assert(limiter.allow("ui_hover",120))
	assert(limiter.allow("step_walk",120))
	assert(not limiter.allow("step_walk",160))
	assert(limiter.allow("hit",120))
	assert(not limiter.allow("hit",339))
	return limiter.allow("hit",340)

func test_music_mapping() -> bool:
	var table := {"stages":{"stage_01":{"pre":"story_calm","battle":"battle_night","post":"story_hope"}},
		"skirmish":{"skirmish_01":{"battle":"battle_indoor"}}}
	assert(Cues.resolve(table,"stage_01","pre")=="story_calm")
	assert(Cues.resolve(table,"stage_01","battle")=="battle_night")
	assert(Cues.resolve(table,"stage_01","post")=="story_hope")
	assert(Cues.resolve(table,"skirmish_01","battle",true)=="battle_indoor")
	assert(Cues.resolve(table,"stage_01","battle",true)=="battle_day")
	return Cues.resolve({},"stage_01","post")=="story_calm"

func test_missing_audio() -> bool:
	assert(Cues.path("title",true).ends_with("/music/title.ogg"))
	assert(Cues.path("hit",false).ends_with("/sfx/hit.wav"))
	assert(Cues.path("missing",true)=="")
	return Cues.path("missing",false)==""

func test_battle_cues() -> bool:
	for i: int in 5:
		assert(Cues.step(i)==["step_walk","step_walk","step_water","step_water","step_fly"][i])
	for i: int in 4:
		assert(Cues.attack(i)==["attack_melee","attack_arc","attack_line","attack_line"][i])
	for i: int in 6:
		assert(Cues.spell(i,1)==["spell_earth","spell_heal","spell_status","spell_status","spell_water","spell_heal"][i])
	assert(Cues.spell(0,0)=="attack_line")
	assert(Cues.spell(0,4)=="spell_sky")
	assert(Cues.hit(0,2)=="hit")
	assert(Cues.hit(1,1)=="hit_resist")
	assert(Cues.hit(1,2)=="hit_strong")
	return Cues.hit(1,4)=="hit_weak"

func test_audio_content() -> bool:
	const Audio = preload("../game/audio.gd")
	const Battle = preload("../game/battle/battle.gd")
	var table := Audio.Style.Pack.dictionary("audio.json")
	for bus: String in Audio.BUSES.values():
		assert(AudioServer.get_bus_index(bus)>=0)
	for stage: Dictionary in Battle.Campaign.stages:
		for phase: String in ["pre","battle","post"]:
			assert(table.stages[stage.id].has(phase))
			assert(table.music.has(Cues.resolve(table,stage.id,phase)))
	for id: String in Battle.MAPS:
		assert(table.skirmish[id].has("battle"))
		assert(table.music.has(Cues.resolve(table,id,"battle",true)))
	for id: String in table.sfx:
		assert(not Cues.path(id,false).is_empty())
	return table.sfx.size()==33
