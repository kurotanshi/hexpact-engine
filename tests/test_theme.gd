extends RefCounted

const Pack = preload("../game/theme_pack.gd")

func test_selection() -> bool:
	assert(Pack.select(Pack.default_id,[])==Pack.default_id)
	assert(Pack.select("missing",["--theme=demo"])=="demo")
	var original := Pack.theme_error
	assert(Pack.select(Pack.default_id,["--theme=../data"])==Pack.default_id)
	assert(Pack.theme_error.contains("../data"))
	Pack.theme_error = original
	assert(Pack.path("test","../data/balance/classes.json")=="")
	return Pack.resolve("maps/unknown.json")==Pack.path(Pack.fallback,"maps/unknown.json")

func test_skirmish_adjustment() -> bool:
	var saved := Pack.manifest
	Pack.manifest = {}
	assert(Pack.load_rules().is_empty() and Pack.skirmish_adjustment==Pack.B.tuning.adjustment)
	for bad: Variant in [0.5,-1,40,null,"14"]:
		Pack.manifest.skirmish_adjustment = bad
		assert(Pack.load_rules().contains("skirmish_adjustment"))
	Pack.manifest = saved
	return Pack.load_rules().is_empty()

func test_nested_defaults() -> bool:
	var original := {"colors":{"paper":"111111","ink":"000000"},"tiles":[1,2]}
	var changed := Pack.overlay(original,{"colors":{"paper":"222222"},"tiles":[3]})
	assert(changed.colors=={"paper":"222222","ink":"000000"})
	return changed.tiles==[3]

func test_assets() -> bool:
	assert(ResourceLoader.exists(Pack.asset("font")))
	assert(Pack.asset("sprites","earth_3_motion").ends_with("earth_3_motion.png"))
	assert(Pack.asset("ui","missing")=="")
	return FileAccess.file_exists(Pack.asset("ui","nine_slice.json"))

func test_text_cannot_change_rules() -> bool:
	var roster := Pack.records("masters")
	var hero: Dictionary = roster.master_00.duplicate(true)
	Pack.apply_text(roster,[{"id":"master_00","name":{"en":"Test"},"class_id":"class_01","creatures":[],"attack":99},{"id":"extra"}])
	assert(roster.master_00.name.en=="Test" and roster.master_00.name.zh==hero.name.zh)
	assert(roster.master_00.class_id==hero.class_id and roster.master_00.creatures==hero.creatures)
	assert(not roster.has("extra") and not roster.master_00.has("attack"))
	for table: String in ["creatures","classes","spells"]:
		var rows := Pack.records(table)
		var row: Dictionary = rows.values()[0]
		Pack.apply_text(rows,[{"id":row.id,"mp":0,"range":999,"element":"test","levels":[]}])
		assert(not row.has("mp") and not row.has("range") and not row.has("element") and not row.has("levels"))
	return true

class TestMain extends "res://game/main.gd":
	func configure_window() -> void:
		# Never read personal settings or change fullscreen mode in a test.
		pass

func test_demo_campaign() -> bool:
	const Saves = preload("../game/saves.gd")
	assert(Pack.select("demo",[])=="demo")
	if "--theme=demo" in OS.get_cmdline_user_args():
		assert(Pack.id=="demo")
	var prefix := Saves.save_prefix(Pack.manifest,Pack.id,Pack.id==Pack.default_id)
	assert(Saves.slot_path("auto")=="user://"+prefix+"auto.json")
	if Pack.id!="demo":
		return true
	assert(Saves.slot_path("settings")=="user://settings.json")
	var game := TestMain.new()
	game.size = Vector2(1280,720)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(game)
	assert(Pack.fallback=="demo")
	assert(Pack.asset("font").begins_with(Pack.path("demo","fonts/")))
	assert(Pack.asset("audio","music/title.ogg").begins_with(Pack.path("demo","audio/")))
	assert(Pack.asset("audio","music/battle_day.ogg").is_empty())
	assert(Pack.asset("sprites","sky_6_motion").is_empty())
	assert(Pack.records("creatures").sky_6.name.en=="sky_6")
	assert(Pack.records("classes").size()==27 and Pack.records("creatures").size()==24)
	for gender: String in ["male","female"]:
		var art_id := game.Style.hero_id(gender,"class_17")
		assert(not Pack.asset("portraits",art_id).is_empty())
		assert(not Pack.asset("avatars",art_id).is_empty())
		assert(not Pack.asset("sprites",art_id+"_motion").is_empty())
	assert(game.Campaign.stages.size()==1)
	game.new_game()
	game.start()
	assert(game.page=="stages")
	game.dialogue("pre")
	assert(game.page=="dialogue" and game.lines.size()==2 and game.story.progress.name in game.lines[0].text)
	game.advance()
	game.advance()
	assert(game.page=="battle" and game.battle.actor!=null)
	assert(game.battle.state.board.size==Vector2i(11,7))
	assert(game.battle.state.board.start_time==360)
	assert(game.battle.state.units[0].species.size()==4)
	game.free()
	return true

func test_missing_assets() -> bool:
	const Style = preload("../game/battle/skin.gd")
	const Piece = preload("../game/battle/piece.gd")
	const Audio = preload("../game/audio.gd")
	var state := preload("fixture.gd").new().battle()
	var seen: Array[Texture2D] = []
	for id: String in ["earth_2","water_2","fire_2","sky_2"]:
		var unit := state.create(0,id,Vector2i.ZERO)
		var piece := Piece.new()
		piece.build(unit,id if Pack.id=="demo" else "missing",Style.side(0))
		for facing: int in [1,3]:
			piece.face(facing,1)
			assert(piece.sprite.texture==Style.token(unit.element()))
			assert(piece.mask.get_true_bit_count()>0 and not piece.mask.get_bit(0,0))
		assert(not seen.has(piece.sprite.texture))
		seen.append(piece.sprite.texture)
		piece.free()
	assert(Style.art("missing","portraits")==Style.blank_portrait(false))
	assert(Style.art("missing","avatars")==Style.blank_portrait(true))
	assert(Style.icon("missing")==Style.token(-1))
	assert(Style.art("glyph_missing")==Style.token(-1))
	var audio := Audio.new()
	audio.unlocked = true
	audio._ready()
	assert(audio.stream("title",true) is AudioStreamOggVorbis)
	assert(audio.stream("hit",false) is AudioStreamWAV)
	audio.music("missing")
	audio.play("missing")
	assert(audio.current.is_empty() and audio.stream("missing",false)==null)
	for player: AudioStreamPlayer in audio.tracks+audio.voices:
		assert(not player.playing)
	audio.free()
	return true

class PortraitProbe extends "res://game/battle/painter.gd":
	var texture: Texture2D

	func image(tex: Texture2D, _x: float, _y: float, _d: float, _pixel: bool = false) -> void:
		texture = tex

func test_demo_skirmish() -> bool:
	if Pack.id!="demo":
		return true
	const Battle = preload("../game/battle/battle.gd")
	var battle := Battle.new()
	battle.size = Vector2(1280,720)
	battle._ready()
	assert(battle.masters.size()==2 and battle.MAPS==["ford","gorge"])
	for index: int in battle.MAPS.size():
		battle.choose_map(index)
		for side: int in 2:
			var master: Dictionary = battle.names[side]
			assert(master.id==["master_00","master_01"][side])
			assert(not Pack.asset("portraits",master.id).is_empty())
			assert(not Pack.asset("avatars",master.id).is_empty())
			assert(battle.state.units[side].species==Battle.B.creatures.keys())
	battle.begin()
	battle.select_cell(battle.actor.pos)
	battle.action(3)
	assert(battle.hud.summon_list.size()==24)
	var probe := PortraitProbe.new()
	var missing := 0
	for id: String in battle.hud.summon_list:
		probe.portrait(id,false,0,0,44)
		if Pack.asset("sprites",id+"_front").is_empty():
			missing += 1
			assert(battle.names[id].name.zh==id)
			var unit := battle.state.create(0,id,Vector2i.ZERO)
			var piece := Battle.Field.Piece.new()
			piece.build(unit,id,Battle.Style.side(0))
			piece.face(3,1)
			assert(probe.texture==Battle.Style.token(unit.element()))
			assert(piece.sprite.texture==probe.texture)
			piece.free()
		else:
			assert(probe.texture==Battle.Style.art(id+"_front","sprites"))
			assert(battle.names[id].name.zh!=id)
	probe.free()
	battle.free()
	return missing==18

class JobMenu extends "res://game/menu.gd":
	# Register the real hit areas without drawing outside a render frame.
	func button(_label: String, x: float, y: float, w: float, h: float, click: Callable,
			_primary: bool = false, _enabled: bool = true, _icon: String = "", hint: String = "",
			_shortcut: String = "", _danger: bool = false) -> void:
		zone(Rect2(x,y,w,h),click,hint)

func test_selectable_jobs() -> bool:
	var legacy := JobMenu.B.classes.keys()
	assert(JobMenu.selectable_jobs({"variants":[{"class_id":"class_04"}]})==legacy)
	for ids: Variant in [[],["class_99"],["class_02","class_02"],42]:
		assert(JobMenu.selectable_jobs({"selectable":ids})==legacy)
	var game := TestMain.new()
	game.menu.free()
	game.menu = JobMenu.new()
	game.size = Vector2(1280,720)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(game)
	var menu := game.menu
	if Pack.id=="demo":
		assert(menu.jobs==legacy.slice(0,18) and game.job=="class_04")
		menu.job_grid()
		assert(menu.zones.size()==18 and menu.zones[17].rect==Rect2(428,309,189,34))
	menu.jobs = legacy
	menu.select_job(legacy[15])
	menu.navigate_jobs(KEY_DOWN)
	assert(game.job==legacy[18])
	menu.navigate_jobs(KEY_UP)
	assert(game.job==legacy[15])
	var config: Dictionary = Pack.json_at("res://tests/extended/protagonist.json")
	var jobs: Array = config.selectable
	menu.jobs = JobMenu.selectable_jobs(config)
	game.new_game()
	menu.job_grid()
	assert(menu.jobs==jobs and menu.zones.size()==12 and game.job==jobs[0])
	menu.select_job("class_04")
	assert(game.job==jobs[0])
	var key := InputEventKey.new()
	key.pressed = true
	for code: Key in [KEY_LEFT,KEY_UP,KEY_RIGHT,KEY_DOWN]:
		key.keycode = code
		game._unhandled_key_input(key)
	assert(game.job==jobs[3])
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	for i: int in jobs.size():
		var rect: Rect2 = menu.zones[i].rect
		assert(rect==Rect2(38+i%2*292.5,119+i/2*38,286.5,34))
		mouse.position = rect.get_center()
		mouse.pressed = true
		menu._gui_input(mouse)
		mouse.pressed = false
		menu._gui_input(mouse)
		assert(game.job==jobs[i])
	key.keycode = KEY_ENTER
	game._unhandled_key_input(key)
	assert(game.story.progress.class_id==jobs[-1])
	var data := game.payload().duplicate(true)
	assert(game.Saves.unpack("slot1",game.Saves.pack(data))==data)
	data.progress.class_id = "class_04"
	game.slots.old = game.Saves.unpack("slot1",game.Saves.pack(data))
	game.slot("old")
	assert(game.story.hero().class_id=="class_04" and game.page=="stages")
	if Pack.id=="demo":
		game.fight()
		assert(game.battle.state.units[0].id=="class_04")
	game.free()
	return true

func test_extra_language() -> bool:
	const Saves = preload("../game/saves.gd")
	var titles: Dictionary = Pack.terms.title
	var old := titles.duplicate()
	Pack.terms.title = {"zh":"甲","en":"A","fr":"B"}
	var sample := {"label":{"zh":"字","en":"fallback"}}
	Pack.fill_languages(sample)
	var ok := Saves.valid_settings({"lang":"fr"}) and Pack.next_language("en")=="fr" and Pack.next_language("fr")=="zh"
	Pack.terms.title = old
	return ok and sample.label.fr=="fallback"

func test_legacy_short_spells() -> bool:
	var rows := Pack.records("spells")
	var original: String = rows.spell_bind.description.en
	Pack.apply_short_spells(rows,{"zh":["一","二"],"en":["First"]})
	assert(rows.spell_rise.description.en=="First" and rows.spell_ebb.description.zh=="二")
	Pack.apply_text(rows,[{"id":"spell_rise","description":{"en":"Override"}}])
	assert(rows.spell_rise.description.en=="Override" and rows.spell_rise.description.zh=="一")
	return rows.spell_bind.description.en==original

# The same pack saves under the same names in development and once exported,
# where it becomes the base pack. Older names are left alone.
func test_save_namespace() -> bool:
	const Saves = preload("../game/saves.gd")
	var named := {"id":"harbor","save_namespace":"harbor"}
	assert(Saves.save_prefix(named,"harbor",false)=="harbor-")
	assert(Saves.save_prefix(named,"harbor",true)=="harbor-")
	assert(Saves.save_prefix({"id":"harbor"},"harbor",true)=="")
	assert(Saves.save_prefix({"id":"harbor"},"harbor",false)=="harbor-")
	for bad: Variant in ["","Harbor","-x","a/b","x".repeat(33),3]:
		assert(Saves.save_prefix({"save_namespace":bad},"harbor",true)=="")
	return Saves.save_prefix({"save_namespace":"h_2"},"x",true)=="h_2-"
