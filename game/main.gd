extends Control

const Audio = preload("audio.gd")
var audio: Audio

const Battle = preload("battle/battle.gd")
const Cutscene = preload("cutscene/cutscene.gd")
const Campaign = preload("campaign.gd")
const Saves = preload("saves.gd")
const Menu = preload("menu.gd")
const Style = preload("battle/skin.gd")

const BASE := Vector2i(1280,720)

var menu := Menu.new()
var battle: Battle
var scene: Cutscene
var story: Campaign
var prefs: Dictionary = Saves.OPTIONS.duplicate()
var page := "title"
var gender := "male"
var job := menu.default_job()
var lines: Array[Dictionary]
var phase: String
var index: int
var unlocked: Array
var acquired: Array = []
# The sets of battle dialogue from the last win, applied when the stage completes.
var battle_effects: Array = []
# Whether the lines on screen follow a loss that moves the story on (#54).
var lost_story := false
# The last line on the dialogue page whose unlocks have been given (#86).
var granted := -1
# The highlighted option while a dialogue line waits for a choice (#81).
var choice_focus := 0
var slots: Dictionary
var slot_errors: Dictionary
var overwrite := ""
var notice := ""

func _ready() -> void:
	theme = Theme.new()
	theme.default_font = Style.fallback_font()
	var problem := Style.Pack.balance_error
	if problem.is_empty():
		problem = Campaign.validation_error()
	if not problem.is_empty():
		menu.free()
		set_process_unhandled_key_input(false)
		Style.show_problem(self,problem)
		return
	configure_window()
	audio = Audio.new()
	add_child(audio)
	audio.apply(prefs)
	menu.sound.connect(audio.play)
	menu.game = self
	add_child(menu)
	resized.connect(layout)
	show_page("title")
	if not Style.Pack.theme_error.is_empty():
		var dialog := AcceptDialog.new()
		dialog.dialog_text = Style.Pack.theme_error
		add_child(dialog)
		dialog.popup_centered()

func configure_window() -> void:
	prefs.merge(Saves.read("settings"),true)
	var window := get_window()
	window.title = Style.terms.title[prefs.lang]
	window.dpi_changed.connect(update_scale)
	window.size_changed.connect(update_scale)
	update_scale()
	if prefs.fullscreen and not OS.has_feature("web"):
		fullscreen.call_deferred()

static func point_scale(pixels: Vector2i,dpi: float) -> float:
	# Small browser canvases and low-resolution Retina windows must still fit the UI.
	var fit := Vector2(pixels)/Vector2(BASE)
	return minf(dpi,minf(fit.x,fit.y))

func update_scale() -> void:
	var window := get_window()
	if window.size.x<=0 or window.size.y<=0:
		return
	var dpi := DisplayServer.screen_get_scale(window.current_screen)
	if not OS.has_feature("web"):
		var minimum := Vector2i(Vector2(BASE)*dpi)
		if window.min_size!=minimum:
			window.min_size = minimum
	var factor := point_scale(window.size,dpi)
	if not is_equal_approx(window.content_scale_factor,factor):
		window.content_scale_factor = factor

func layout() -> void:
	var factor := 0.85 if prefs.compact else 1.0
	menu.scale = Vector2.ONE*factor
	menu.size = Vector2(BASE)
	menu.position = (size-menu.size*factor)/2
	menu.queue_redraw()

func show_page(id: String) -> void:
	if page!=id:
		if id in ["settings","log","save","continue","new"] or (id=="pause" and page=="battle"):
			audio.play("ui_open")
		elif page in ["settings","log","save","continue","new","pause"]:
			audio.play("ui_close")
	audio.dialogue = id in ["dialogue","log","scene"]
	if id in ["title","stages"]:
		audio.music("title")
	page = id
	notice = ""
	overwrite = ""
	menu.visible = id not in ["battle","scene"]
	if battle:
		battle.visible = not menu.visible
		battle.process_mode = PROCESS_MODE_INHERIT if battle.visible else PROCESS_MODE_DISABLED
	menu.reset()
	layout()

func close_battle() -> void:
	if battle:
		battle.process_mode = PROCESS_MODE_DISABLED
		battle.hide()
		battle.queue_free()
		battle = null

func title() -> void:
	close_battle()
	story = null
	show_page("title")

func new_game() -> void:
	gender = "male"
	job = menu.default_job()
	show_page("new")

func choose_gender(value: String) -> void:
	if menu.edit.text==Campaign.default_name(gender,prefs.lang):
		menu.edit.text = Campaign.default_name(value,prefs.lang)
	gender = value

func start() -> void:
	var chosen := menu.edit.text.strip_edges()
	story = Campaign.new()
	story.start(gender,Campaign.default_name(gender,prefs.lang) if chosen=="" else chosen,job)
	unlocked = []
	acquired = []
	stages()

func stages() -> void:
	story.forget_choices()
	story.easier = false
	lost_story = false
	story.selected = Campaign.stage_index(story.progress.next_id)
	show_page("stages")

func select_stage(index_to_play: int) -> void:
	if story.select(index_to_play):
		unlocked = []
		acquired = []

func dialogue(which: String) -> void:
	if which=="pre":
		audio.stage(Campaign.stages[story.selected].id,which)
	# A new attempt, or a loss, drops the choices of the last one, unless the
	# loss moves the story on (#54).
	if which=="pre" or (which=="defeat" and not Campaign.continues(story.selected)):
		story.forget_choices()
	phase = which
	index = 0
	choice_focus = 0
	lines = story.lines(story.selected,phase,prefs.lang)
	if not perform():
		granted = -1
		grant_through(0)
		show_page("dialogue")

# Plays the staged version on the field when the stage has a script for this phase.
func perform() -> bool:
	var player := Cutscene.new()
	if not player.prepare(story,story.selected,phase,prefs.lang,bool(prefs.get("depth",true))):
		player.free()
		return false
	player.instant = prefs.instant
	player.speed = prefs.speed
	player.decor = prefs.decor
	scene = player
	player.finished.connect(end_scene)
	player.advanced.connect(audio.play.bind("dialogue_advance"))
	player.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	show_page("scene")
	add_child(player)
	return true

func end_scene() -> void:
	if scene:
		scene.queue_free()
		scene = null
	next_phase()

func advance(skip: bool = false) -> void:
	# A choice waits for the player, skipping included.
	if choosing():
		return
	audio.play("ui_cancel" if skip else "dialogue_advance")
	if skip:
		# Skipping stops at the next choice; the lines passed still unlock.
		for i: int in range(index+1,lines.size()):
			if lines[i].has("choices"):
				index = i
				choice_focus = 0
				grant_through(index)
				menu.queue_redraw()
				return
	if not skip and index+1<lines.size():
		index += 1
		choice_focus = 0
		grant_through(index)
		menu.queue_redraw()
		return
	grant_through(lines.size()-1)
	next_phase()

# Gives the unlocks of every line up to the i-th that has not given them yet,
# noting the notice on its line when the theme or the line asks for one (#86).
func grant_through(i: int) -> void:
	if page=="scene" or phase=="ending":
		return
	for j: int in range(granted+1,mini(i,lines.size()-1)+1):
		if lines[j].has("unlocks"):
			var gained := story.unlock(lines[j].unlocks)
			var words := story.notice(lines[j].unlocks,gained,prefs.lang)
			if not words.is_empty():
				lines[j].notice = words
				lines[j].noticed = gained
	granted = maxi(granted,i)

# Whether the line on screen still waits for the player to pick an option.
func choosing() -> bool:
	return page=="dialogue" and index<lines.size() and lines[index].has("choices") and not lines[index].has("picked")

func move_choice(step: int) -> void:
	if choosing():
		choice_focus = posmod(choice_focus+step,lines[index].choices.size())
		audio.play("ui_hover")
		menu.queue_redraw()

# Picks an option: keeps its sets for this attempt, notes it for the log and
# reads the lines after it again, since their requires may now differ.
func choose(option: int) -> void:
	if not choosing() or option<0 or option>=lines[index].choices.size():
		return
	var picked: Dictionary = lines[index].choices[option]
	story.choose(phase,picked.sets)
	lines[index].picked = picked.text
	lines = lines.slice(0,index+1)+story.lines(story.selected,phase,prefs.lang,int(lines[index].source)+1)
	# An option's unlocks come at once; with a notice the line stays to show it,
	# joined with the line's own notice, if any.
	var words := story.option_notice(lines[index].get("noticed",{}),picked.unlocks,story.unlock(picked.unlocks),prefs.lang)
	if not words.is_empty():
		lines[index].notice = words
		menu.queue_redraw()
		return
	advance()

func next_phase() -> void:
	match phase:
		"pre": fight()
		"post":
			var stage: Dictionary = Campaign.stages[story.selected]
			acquired = stage.get("collectibles",[]).filter(func(item: Dictionary) -> bool: return not story.owns(item.creature)) if stage.id==story.progress.next_id else []
			unlocked = story.complete(story.selected,battle_effects)
			battle_effects = []
			stages()
			autosave()
		"ending": stages()
		"defeat":
			if lost_story:
				finish_lost()
			else:
				show_page("defeat")
		"post_defeat": finish_lost()

# Starts the battle again from the defeat page, with on_defeat.easier's
# adjustments when easier is true (#54).
func retry(easier: bool = false) -> void:
	story.easier = easier
	lost_story = false
	dialogue("pre")

# Moves the story on after a loss (#54): the post_defeat lines, or the defeat
# lines where there are none and they have not played yet, then the clear.
func continue_lost() -> void:
	story.foresee(story.selected,battle_effects,true)
	lost_story = true
	var talk := story.dialogue(story.selected)
	if talk.has("post_defeat"):
		dialogue("post_defeat")
	elif page!="defeat":
		dialogue("defeat")
	else:
		finish_lost()

func finish_lost() -> void:
	var rewards := Campaign.rewards(story.selected,true)
	acquired = rewards.get("collectibles",[]).filter(func(item: Dictionary) -> bool: return not story.owns(item.creature)) if story.first_clear(story.selected) else []
	unlocked = story.complete(story.selected,battle_effects,true)
	battle_effects = []
	stages()
	autosave()

func autosave() -> void:
	if not Saves.write("auto",payload()):
		notice = "failed"
		audio.play("ui_error")

func choose_ending(choice: Dictionary) -> void:
	if story.progress.next_id!="" or story.progress.get("ending",choice.id)!=choice.id or not story.allows(choice):
		return
	story.progress.ending = choice.id
	phase = "ending"
	index = 0
	lines = story.localized(choice.lines,prefs.lang)
	show_page("dialogue")
	autosave()

func fight(data: Dictionary = {}) -> void:
	battle_effects = []
	if story:
		story.outlook = {}
	battle = Battle.new()
	battle.campaign = story
	battle.cpu = [false,true]
	if data.has("battle"):
		battle.cpu.assign(data.cpu)
		battle.selected.assign(data.selected)
		battle.map_index = data.map_index
		battle.resume_data = data.battle
	battle.sound.connect(audio.play)
	battle.started.connect(battle_music)
	battle.outcome.connect(audio.music)
	battle.menu_requested.connect(pause_battle)
	battle.finished.connect(result)
	battle.language_changed.connect(language)
	battle.display_changed.connect(display_changed)
	battle.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	apply_options()
	show_page("battle")
	add_child(battle)

func battle_music() -> void:
	if story:
		audio.stage(Campaign.stages[story.selected].id,"battle")
	else:
		audio.stage(Battle.MAPS[battle.map_index],"battle",true)

func result(won: bool) -> void:
	var index_won := story.selected
	# A must-lose stage plays a win as the scripted loss (#54).
	var lost := not won or Campaign.must_lose(index_won)
	var moves_on := not lost or Campaign.continues(index_won)
	var post := Audio.Cues.resolve(audio.table,Campaign.stages[index_won].id,"post") if not lost else ""
	audio.music("defeat" if lost else "victory",post)
	# A retry starts the battle over, so only the lines of this battle count; a
	# battle save keeps the lines already played. The lines after it see them.
	battle_effects = story.battle_sets(index_won,battle.fired) if moves_on else []
	if not lost:
		story.foresee(index_won,battle_effects)
	close_battle()
	if not lost:
		dialogue("post")
	elif moves_on and Campaign.defeat_offers(index_won)==["continue"]:
		continue_lost()
	else:
		dialogue("defeat")

func pause_battle() -> void:
	if battle.phase==Battle.Phase.SETUP:
		title()
		return
	show_page("pause")

func resume() -> void:
	apply_options()
	show_page("battle")
	battle.settings = false
	battle.next_turn()

func apply_options() -> void:
	battle.lang = prefs.lang
	battle.compact = prefs.compact
	battle.speed = prefs.speed
	battle.field.instant = prefs.instant
	battle.hud.instant = prefs.instant
	battle.click_attack = prefs.click_attack
	battle.depth_of_field = prefs.depth
	battle.field.decor = prefs.decor
	battle.sync_depth()

func display_changed() -> void:
	prefs.compact = battle.compact
	prefs.instant = battle.hud.instant
	prefs.click_attack = battle.click_attack
	prefs.depth = battle.depth_of_field
	prefs.decor = battle.field.decor
	store_options()

func language(value: String) -> void:
	prefs.lang = value
	store_options()

func fullscreen() -> void:
	get_window().mode = Window.MODE_FULLSCREEN if prefs.fullscreen else Window.MODE_WINDOWED

func option(key: String) -> void:
	match key:
		"lang": prefs.lang = Style.Pack.next_language(prefs.lang)
		"speed": prefs.speed = 1 if prefs.speed==4 else prefs.speed*2
		"decor": prefs.decor = (prefs.decor+2)%3
		_: prefs[key] = not prefs[key]
	if key=="fullscreen":
		fullscreen()
	store_options()
	layout()

func volume(value: float,key: String) -> void:
	prefs[key] = int(value)
	store_options()
	menu.queue_redraw()

func store_options() -> void:
	get_window().title = Style.terms.title[prefs.lang]
	audio.apply(prefs)
	notice = "" if Saves.write("settings",prefs) else "failed"
	if notice=="failed":
		audio.play("ui_error")

func payload() -> Dictionary:
	var data := {"progress":story.progress if story else {}}
	if story:
		data.stage = story.selected
	if battle:
		data.battle = Battle.Snapshot.encode(battle.state)
		if data.battle.is_empty():
			return {}
		if not battle.fired.is_empty():
			data.battle.dialogue_fired = battle.fired.duplicate()
		data.cpu = battle.cpu
		data.selected = battle.selected
		data.map_index = battle.map_index
	return data

func slot_page(mode: String) -> void:
	for id: String in Saves.SLOTS:
		slots[id] = Saves.read(id,slot_errors)
	show_page(mode)

func slot_status(id: String) -> String:
	var status: String = slot_errors.get(id,"empty")
	return status if Style.terms.has(status) else "failed"

func slot(id: String) -> void:
	var data: Dictionary = slots[id]
	if page=="save":
		if (not data.is_empty() or slot_errors.has(id)) and overwrite!=id:
			overwrite = id
			return
		var ok := Saves.write(id,payload())
		if ok:
			back()
		notice = "saved" if ok else "failed"
		audio.play("ui_confirm" if ok else "ui_error")
		return
	if data.is_empty():
		notice = slot_status(id)
		return
	close_battle()
	unlocked = []
	acquired = []
	story = null
	if not data.progress.is_empty():
		story = Campaign.new()
		story.progress = data.progress
		story.selected = data.stage
	if data.has("battle"):
		fight(data)
	else:
		show_page("stages")

func back() -> void:
	if page=="log":
		show_page("dialogue")
	elif page=="pause":
		resume()
	elif page=="defeat":
		stages()
	elif battle:
		show_page("pause")
	elif story:
		show_page("stages")
	else:
		title()

func _unhandled_key_input(event: InputEvent) -> void:
	if page in ["battle","scene"] or not event.pressed or event.echo:
		return
	if event.keycode==KEY_ESCAPE:
		if page!="dialogue":
			audio.play("ui_cancel")
		if page=="dialogue":
			advance(true)
		else:
			back()
	elif page=="new" and not menu.edit.has_focus():
		if event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			start()
		else:
			menu.navigate_jobs(event.keycode)
	elif page=="dialogue" and choosing():
		match event.keycode:
			KEY_UP,KEY_LEFT: move_choice(-1)
			KEY_DOWN,KEY_RIGHT,KEY_TAB: move_choice(1)
			KEY_SPACE,KEY_ENTER,KEY_KP_ENTER: choose(choice_focus)
			_:
				if event.keycode>=KEY_1 and event.keycode<=KEY_9:
					choose(event.keycode-KEY_1)
	elif page=="dialogue" and event.keycode in [KEY_SPACE,KEY_ENTER]:
		advance()

# Controllers pick dialogue options with the d-pad and the accept button.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton or event is InputEventJoypadMotion) or not choosing():
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_left"):
		move_choice(-1)
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_right"):
		move_choice(1)
	elif event.is_action_pressed("ui_accept"):
		choose(choice_focus)
