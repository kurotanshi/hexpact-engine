extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")
const Saves = preload("../game/saves.gd")
const Session = preload("../core/battle_session.gd")
const Replay = preload("../core/battle_replay.gd")
const Score = preload("../core/ai/scoring.gd")
const CPU = preload("../core/ai/cpu.gd")

func test_extended_theme() -> bool:
	var error := B.load_balance("res://tests/extended/balance")
	assert(error.is_empty(),error)
	var ok := exercise_theme()
	var previous := Battle.Campaign.masters
	Battle.Campaign.masters = Battle.Style.Pack.records("masters")
	ok = ok and exercise_master_spells()
	Battle.Campaign.masters = previous
	var pack := Battle.Style.Pack.id
	var restored := B.load_balance(Battle.Style.Pack.path(pack,"balance"))
	return ok and restored.is_empty()

func exercise_theme() -> bool:
	var master: Dictionary = Battle.Style.Pack.records("masters").master_02
	assert(master.class_id=="class_03" and master.creatures==["earth_7"])
	assert(not B.masters.master_02.has("name"))
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	ui.summon_tab = 1
	ui.scroll = 99
	ui.hud.refresh_summon_list()
	assert(ui.actor.species.size()==25 and ui.hud.summon_list.size()==7)
	assert(ui.scroll==7-ui.hud.VISIBLE_ROWS and "earth_7" in ui.hud.summon_list)
	assert(ui.names.has("earth_7") and ui.spells.has("skill_earth_7"))
	assert(B.creatures.earth_1.move==4 and B.creatures.earth_1.basic==1)
	var s := ui.state
	ui.free()
	assert(Score.new(s.clone(),0).species_scores().has("earth_7"))
	# Limit this turn's roster to prove the AI can select the new species.
	s.units[0].species = ["earth_7"]
	var session := Session.new(s)
	var recorder := Replay.new(session)
	var turn := session.advance()
	var cmd := CPU.choose(s,turn.actor)
	assert(cmd.kind=="summon" and cmd.id=="earth_7" and recorder.submit(cmd).ok)
	var unit: Unit = s.units[-1]
	assert(unit.id=="earth_7" and unit.basic().id==101 and unit.skills==["skill_earth_7"])
	var replay := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
	assert(replay.ok and snapshot(replay.state)==snapshot(s))
	var payload := {"progress":{},"cpu":[true,true],"selected":[0,1],"map_index":0,"battle":Saves.Snapshot.encode(s)}
	var loaded := Saves.unpack("slot1",Saves.pack(payload))
	assert(not loaded.is_empty() and snapshot(Saves.Snapshot.decode(loaded.battle))==snapshot(s))
	var heal := battle()
	var healer := heal.create(0,"earth_1",Vector2i.ONE)
	healer.hp = 5
	activate(heal,healer)
	var decision := CPU.choose(heal,healer.serial)
	assert(decision.get("id")=="skill_mend" and A.apply(heal,decision).ok and healer.hp>5)
	var duel := battle()
	var caster := duel.create(0,"earth_7",Vector2i.ONE)
	var enemy := duel.create(1,"water_1",Vector2i(2,1))
	activate(duel,caster)
	var result := A.cast(duel,caster.serial,caster.skills[0],enemy.pos)
	return result.ok and enemy.hp==7 and duel.mp[0]==52

func exercise_master_spells() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var skills: Array = ui.state.units[0].skills
	assert(skills.slice(0,3)==["spell_rime","spell_slate","spell_bind"])
	ui.begin()
	ui.select_cell(ui.actor.pos)
	ui.action(2)
	assert(ui.phase==Battle.Phase.SPELL)
	ui.free()
	var story := Battle.new()
	story.size = Vector2(1280,720)
	story.campaign = Battle.Campaign.new()
	story.campaign.start("male","Test","class_04")
	story._ready()
	assert(story.state.units[0].skills==skills)
	story.free()
	for i: int in 3:
		var s := battle()
		assert(s.setup_skirmish(s.board,1,B.masters.master_00,B.masters.master_02,14))
		assert(s.units[1].skills.is_empty())
		var victim := s.create(1,"earth_1",Vector2i.ONE)
		var session := Session.new(s)
		var recorder := Replay.new(session)
		assert(session.advance().actor==0)
		assert(recorder.submit({"actor":0,"kind":"cast","id":skills[i],"target":victim.pos}).ok)
		assert((victim.flags & 7)==[4,2,1][i] and victim.remaining>0)
		var replay := Replay.play(JSON.parse_string(JSON.stringify(recorder.data)))
		assert(replay.ok and snapshot(replay.state)==snapshot(s))
	return true
