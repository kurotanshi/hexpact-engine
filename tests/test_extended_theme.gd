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
