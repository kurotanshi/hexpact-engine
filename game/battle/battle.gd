extends Control

const Scheduler = preload("cpu_scheduler.gd")
const Triggers = preload("dialogue_triggers.gd")
const Snapshot = preload("res://core/battle_save.gd")
const Campaign = preload("../campaign.gd")
const Cues = preload("../audio_cues.gd")
signal sound(id: String)
signal started
signal outcome(id: String)
signal finished(won: bool)
signal menu_requested
signal language_changed(language: String)
signal display_changed
signal exchange_finished
var dialogue: Triggers
var scheduler := Scheduler.new()
var fired: Array[String] = []
var exchange: Array[Dictionary] = []
var line_index := 0
var dialogue_focus := Grid.NONE
var dialogue_other := Grid.NONE
var campaign: Campaign
var cpu: Array[bool] = [false,false]
var speed := 1
var resume_data: Dictionary
var pause_pending := false
# The end event when a win or lose condition ended the battle (#55), else {}.
var objective_end: Dictionary = {}

const State = preload("res://core/battle_state.gd")
const Board = preload("res://core/battle_map.gd")
const Unit = preload("res://core/unit.gd")
const Actions = preload("res://core/actions.gd")
const Timeline = preload("res://core/timeline.gd")
const Combat = preload("res://core/combat.gd")
const Session = preload("res://core/battle_session.gd")
const B = preload("res://core/balance.gd")
const Field = preload("field.gd")
const Grid = preload("grid.gd")
const Style = preload("skin.gd")
static var MAPS: Array = Campaign.maps
const A = preload("analysis.gd")
const Hex = preload("res://core/hex.gd")
const Movement = preload("res://core/movement.gd")
const Objectives = preload("res://core/objectives.gd")
const Hud = preload("hud.gd")
enum Phase { SETUP, MOVE, DISMISS, ACTION, SPELL, SUMMON, TARGET, FACE, PLAY, END }

var lang: String = "zh"
var masters: Array
var classes: Dictionary
var names: Dictionary
var selected: Array[int] = [0,1]
# Skirmish only: 0 follows the map's scenery set, n picks the nth set.
var scenery_choice := 0
var map_index: int = 0
var session: Session
var state: State
var actor: Unit
var phase: Phase = Phase.SETUP
var field := Field.new()
var hud := Hud.new()
var spells: Dictionary
var inspected: int = -1
var selected_unit: int = -1:
	set(value):
		selected_unit = value
		field.selected = value
		field.refresh_marks()
var analysis_menu: bool
var settings: bool
var compact: bool
var dismiss_id: int = -1
var dismiss_from := Phase.MOVE
var routes: Dictionary
var peek := Vector2i(-1,-1)
var layer := Vector2i(-1,-1)
var pins: Array[Vector2i] = []
var cache: Dictionary = {}
var held: int = -1
var last_space: int = -1000
var forecast: Array[Dictionary] = []
var favorable: bool
var message: String
var tutorial: String
var first_summon := true
var summon_tab: int
var scroll: int
var previous_size: Vector2
var commands: Dictionary
var options: Dictionary
var pending: Dictionary
var effect: Dictionary
var before_target: Phase
var auto_target: bool
var draft: State
# Direct attack waits for a second click or Enter before it resolves.
var aim := Vector2i(-1, -1)
var click_attack := false
var depth_of_field := true

func _ready() -> void:
	for id: String in Style.Pack.skirmish_ids:
		masters.append(Campaign.masters[id])
	classes = Style.Pack.records("classes")
	names = Style.Pack.records("creatures")
	spells = Style.Pack.records("spells")
	add_child(field)
	hud.sound.connect(sound.emit)
	hud.game = self
	field.overlay_ui = hud
	add_child(hud)
	field.inspected.connect(open_unit)
	field.pointed.connect(inspect)
	field.chosen.connect(select_cell)
	resized.connect(layout)
	if not setup():
		return
	if campaign or not resume_data.is_empty():
		resume_data = {}
		begin()

# Who speaks in the advisor panel: "advisor", another speaker a campaign stage
# names, or null when that stage hides the panel.
func panel_speaker() -> Variant:
	return Campaign.stage_advisor(Campaign.stages[campaign.selected]) if campaign else "advisor"

func panel_name() -> String:
	var who: Variant = panel_speaker()
	return term("advisor") if who=="advisor" or who==null else campaign.speaker_name(who,lang)

func unit_name(u: Unit) -> String:
	return record(u).name[lang]

# The name and portrait record of a unit: its master, the character a named
# third-party unit stands for ("as"), or its species.
func record(u: Unit) -> Dictionary:
	if u.master():
		return names[u.side]
	var who := character(u)
	return Campaign.masters[who] if not who.is_empty() else names[u.id]

# The battle's win and lose conditions as text, in declaration order (#55).
func objective_lines() -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	if not state or not state.board:
		return lines
	for key: String in Objectives.LISTS:
		var conditions: Array = state.board.objectives.get(key,[])
		for i: int in conditions.size():
			lines.append({"key":key,"index":i,"text":objective_line(key,conditions[i])})
	return lines

func objective_line(key: String, condition: Dictionary) -> String:
	return term("objective_"+key)+" · "+objective_text(condition)

# A condition's own text, or one built from the theme's terms.
func objective_text(condition: Dictionary) -> String:
	var own: Variant = condition.get("text")
	if own is Dictionary and own.get(lang) is String:
		return own[lang]
	match condition.type:
		"survive_until":
			var at: int = state.board.start_time+condition.minutes
			return term("objective_time")%("%02d:%02d"%[at/60%24,at%60])
		"reach":
			var who := objective_unit(condition.unit) if condition.has("unit") else \
				(unit_name(state.units[condition.side]) if condition.get("master",false) else word("objective_sides",condition.side))
			return term("objective_reach")%who
		"unit_dead":
			return term("objective_dead")%objective_unit(condition.unit)
	return ""

# The name of a unit an objective names, also before a late team arrives.
func objective_unit(id: String) -> String:
	var u: Unit = Objectives.unit_for(state,id)
	if u:
		return unit_name(u)
	var found := Objectives.member(state.board.parties,id)
	if found.is_empty():
		return id
	var member: Dictionary = state.board.parties[found[0]].units[found[1]]
	if member.get("as") is String and Campaign.masters.has(member.as):
		return Campaign.masters[member.as].name[lang]
	return names[member.creature].name[lang] if names.has(member.creature) else id

# The goal a reach condition marks on this tile, or "".
func objective_at(p: Vector2i) -> String:
	if not state or not state.board:
		return ""
	for key: String in Objectives.LISTS:
		for condition: Dictionary in state.board.objectives.get(key,[]):
			if condition.type=="reach" and [p.x,p.y] in condition.tiles:
				return objective_line(key,condition)
	return ""

func character(u: Unit) -> String:
	var who := Triggers.character(state,u) if state else ""
	return who if Campaign.masters.has(who) else ""

func term(key: String) -> String:
	return Style.terms[key][lang]

func word(key: String, index: int) -> String:
	return Style.terms[key][lang][index]

# A campaign stage may replace single advisor tips for its own battle only.
func tip_entry(key: String) -> Variant:
	return Campaign.stage_tip(Campaign.stages[campaign.selected],key) if campaign else Style.terms.tips[key]

func tip(key: String) -> String:
	return tip_entry(key)[lang]

func tip_line(key: String, index: int) -> String:
	return tip_entry(key)[lang][index]

static func roster_error(stage: Dictionary) -> String:
	for key: String in ["opponent_creatures","player_creatures"]:
		if not stage.has(key):
			continue
		var problem := B.roster_error(stage[key])
		if not problem.is_empty():
			return "%s.%s %s" % [stage.id,key,problem]
	return Campaign.adjustment_error(stage)

func setup_failed(reason: String) -> bool:
	state = null
	hud.hide()
	field.hide()
	Style.show_problem(self,reason+"\nEsc · "+term("home"))
	return false

func setup() -> bool:
	scheduler.cancel()
	phase = Phase.SETUP
	dialogue = Triggers.new(names)
	fired.clear()
	settings = false
	pause_pending = false
	actor = null
	draft = null
	dismiss_id = -1
	inspected = -1
	selected_unit = -1
	analysis_menu = false
	objective_end = {}
	first_summon = true
	tutorial = ""
	hud.reset()
	clear_analysis()
	field.locked = false
	field.facing = false
	field.ghost = Grid.NONE
	field.path.clear()
	field.summoning = false
	field.invalid.clear()
	field.friendly.clear()
	field.losses.clear()
	var board := Board.new()
	var reinforcements: Array = []
	var players: Array[Dictionary] = []
	if campaign:
		var stage: Dictionary = Campaign.stages[campaign.selected]
		var problem := roster_error(stage)
		if not problem.is_empty():
			return setup_failed(problem)
		var entries: Variant = campaign.dialogue(campaign.selected).get("battle",[])
		fired.assign(resume_data.get("dialogue_fired",[]))
		board = campaign.stage_board(campaign.selected)
		names[0] = campaign.player(stage)
		names[1] = Campaign.masters[stage.opponent_id]
		dialogue.load_entries(stage.id,entries,board,campaign,lang)
		# The hero keeps the campaign unlocks even on stages with a guest roster.
		var allies: Array = names[0].creatures
		if stage.get("player_master","hero")!="hero":
			allies = stage.get("player_creatures",allies)
		players.append({"id":names[0].class_id,"species":allies,
			"adjustment":campaign.adjustment(stage,"player_adjustment")})
		players.append({"id":names[1].class_id,"species":stage.get("opponent_creatures",names[1].creatures),
			"adjustment":campaign.adjustment(stage,"opponent_adjustment")})
		for side: int in 2:
			if B.added_master(names[side].id):
				players[side].master_id = names[side].id
			if names[side].has("skills"):
				players[side].skills = names[side].skills
		reinforcements = stage.get("reinforcements",[])
		cpu = [false,true]
	else:
		board.read(Style.Pack.resolve("maps/%s.json" % MAPS[map_index]))
		for side: int in 2:
			names[side] = masters[selected[side]]
	state = State.new()
	if not resume_data.is_empty():
		state = Snapshot.decode(resume_data)
		if not state:
			return setup_failed(term("invalid_save"))
		if not campaign:
			# Free battles have no third parties, even in a hand-edited save.
			if not state.teams.is_empty():
				return setup_failed(term("invalid_save"))
			for side: int in 2:
				state.units[side].species = B.recruitable()
		first_summon = state.units.size()==2
	else:
		var valid := state.setup(board,1,players,reinforcements) if campaign else \
				state.setup_skirmish(board,1,names[0],names[1],Style.Pack.skirmish_adjustment)
		if not valid:
			var source: String = Campaign.stages[campaign.selected].id if campaign else MAPS[map_index]
			return setup_failed(source+" · "+state.setup_error)
	# Level, then the player's skirmish pick, then the map, then the theme default.
	var looks: Array = [state.board.scenery]
	if resume_data.is_empty():
		looks = [board.scenery]
		if campaign:
			looks.push_front(Campaign.stages[campaign.selected].get("scenery"))
		elif scenery_choice>0 and scenery_choice<=Field.SETS.sets.size():
			looks.push_front(Field.SETS.sets.keys()[scenery_choice-1])
	state.board.scenery = Style.Pack.choose_scenery(Field.SETS,looks)
	session = Session.new(state)
	field.load_board(state,names,true)
	hud.show()
	layout()
	return true

func sync_depth() -> void:
	field.depth_mode = 0 if not depth_of_field else (2 if phase==Phase.PLAY else 1)

func layout() -> void:
	sync_depth()
	if state == null:
		return
	var factor := 0.85 if compact else 1.0
	# Compensate for the compact transform and smooth fractional glyph edges.
	hud.minimum_text_size = 16 if compact else 14
	hud.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if compact else CanvasItem.TEXTURE_FILTER_NEAREST
	hud.scale = Vector2.ONE*factor
	hud.size = size/factor
	field.size = size
	field.lang = lang
	field.face_tip = tip("face")
	field.locked = settings or dismiss_id>=0 or phase in [Phase.END,Phase.PLAY]
	if field.lens:
		var safe := Rect2(8,70,hud.size.x-436,hud.size.y-150) if phase==Phase.SETUP else hud.board_area()
		if not exchange.is_empty():
			safe = Rect2(0,64,hud.size.x,hud.size.y-hud.BOX-120)
		safe.position *= factor
		safe.size *= factor
		var resized_view := previous_size!=size
		var refit := field.lens.safe!=safe
		field.lens.safe = safe
		if resized_view or (refit and dialogue_focus==Grid.NONE):
			field.fit()
			previous_size = size
		field.resize_view()
		if not exchange.is_empty():
			var first := Grid.center(state.board,dialogue_focus)
			if dialogue_other==Grid.NONE:
				field.center_camera(first)
			else:
				var second := Grid.center(state.board,dialogue_other)
				field.center_camera((first+second)*0.5)
				var inset := safe.grow_individual(-32,-96,-32,-32)
				while field.lens.distance>0 and field.lens.distance<field.lens.fitted and (not inset.has_point(field.lens.screen(first)) or not inset.has_point(field.lens.screen(second))):
					field.lens.distance = minf(field.lens.fitted,field.lens.distance*1.2)
					field.lens.update_pose()
	hud.refresh()

func choose_map(index: int) -> void:
	map_index = index
	setup()

func choose_scenery(index: int) -> void:
	scenery_choice = index
	setup()

func choose_master(index: int, side: int) -> void:
	selected[side] = index
	setup()

func toggle_cpu(side: int) -> void:
	cpu[side] = not cpu[side]
	hud.queue_redraw()

func toggle() -> void:
	lang = Style.Pack.next_language(lang)
	language_changed.emit(lang)
	layout()

func begin() -> void:
	started.emit()
	field.preview = false
	hud.refresh()
	next_turn()

func open_unit(p: Vector2i) -> void:
	# A fast second press counts as a double-click. Confirm the aimed strike instead of opening details.
	if phase==Phase.ACTION and aim==p and options.has(p):
		execute(options[p])
		return
	var u := field.state.at(p)
	if u and phase not in [Phase.PLAY,Phase.END,Phase.SETUP]:
		inspected = u.serial
		analysis_menu = false
		layout()

func subject() -> int:
	if field.located>=0:
		return field.located
	if inspected>=0:
		return inspected
	var u := field.state.at(field.hover)
	if u:
		return u.serial
	return selected_unit if selected_unit>=0 else actor.serial

func inspect(p: Vector2i) -> void:
	if phase in [Phase.SETUP,Phase.PLAY,Phase.END]:
		return
	if phase!=Phase.FACE:
		field.path.clear()
	if phase==Phase.MOVE and commands.has(p):
		var q := p
		while q!=actor.pos:
			field.path.push_front(q)
			q = routes.previous[q]
		field.path.push_front(q)
	if phase==Phase.FACE:
		if p!=Grid.NONE and p!=field.destination:
			preview_face(Hex.direction(field.destination,p))
	elif phase==Phase.ACTION and aim!=Grid.NONE:
		if options.has(p) and p!=aim:
			arm(p)
	elif phase in [Phase.ACTION,Phase.TARGET]:
		highlight_area(p)
	update_hold()
	hud.queue_redraw()

func preview_face(index: int) -> void:
	field.active.facing = index
	if field.pieces.has(actor.serial):
		field.pieces[actor.serial].face(index,field.lens.sign_x)
	field.queue_redraw()

func update_hold() -> void:
	var id := field.located
	var u := field.state.at(field.hover)
	if u:
		id = u.serial
	var key := Vector2i(id,held) if id>=0 and held>=0 else Grid.NONE
	if key!=peek:
		peek = key
		update_layers()

func clear_analysis() -> void:
	layer = Grid.NONE
	peek = Grid.NONE
	held = -1
	pins.clear()
	cache.clear()
	field.overlays.clear()
	field.dirty = true
	hud.queue_redraw()

func analyze(mode: int, id: int = -1) -> void:
	if id<0:
		id = subject()
	analysis_menu = false
	if mode==A.INFO:
		inspected = -1 if inspected==id else id
	else:
		var key := Vector2i(actor.serial if mode==A.FOES else id,mode)
		layer = Grid.NONE if key==layer else key
		update_layers()
	layout()

func pin() -> void:
	var key := peek if peek!=Grid.NONE else layer
	if key==Grid.NONE or key.y==A.FOES:
		key = Vector2i(subject(),A.THREAT)
	for old: Vector2i in pins:
		if old.x==key.x:
			pins.erase(old)
			if key==old:
				layer = Grid.NONE
				update_layers()
				return
	if pins.size()<3:
		pins.append(key)
		layer = Grid.NONE
	update_layers()

func visible_layers() -> Array[Vector2i]:
	var keys := pins.duplicate()
	var current := peek if peek!=Grid.NONE else layer
	if current!=Grid.NONE and not keys.has(current):
		keys.append(current)
	return keys

func update_layers() -> void:
	field.overlays.clear()
	for key: Vector2i in visible_layers():
		if not cache.has(key):
			if key.y==A.FOES:
				var union: Dictionary = {}
				for u: Unit in field.state.units:
					if u.alive() and not state.allied(u.side,actor.side):
						union.merge(A.layers(field.state,u.serial,A.THREAT).get("threat",{}))
				cache[key] = {"threat":union}
			else:
				cache[key] = A.layers(field.state,key.x,key.y)
		field.overlays.append(cache[key])
	field.dirty = true
	hud.queue_redraw()

func _exit_tree() -> void:
	scheduler.finish()

func _process(delta: float) -> void:
	var job := scheduler.poll(delta)
	if job:
		state.rng = job.snapshot.rng
		message += "  ·  "+title_for(job.command)
		execute(job.command)

func next_turn() -> void:
	if state.pending_resolution:
		return
	scheduler.cancel()
	phase = Phase.PLAY
	field.point(Grid.NONE)
	sync_depth()
	var old: State = state.clone()
	var turn := session.advance()
	actor = session.actor
	if not turn.events.is_empty():
		await animate(old,turn.events)
	if not actor:
		# A time condition can end the battle while the clock runs (#55).
		if turn.events.any(func(event: Dictionary) -> bool: return event.type=="end"):
			conclude(turn.events)
			return
		phase = Phase.END
		layout()
		return
	field.active = actor
	field.marker_age = 0
	field.state = state
	layer = Grid.NONE
	peek = Grid.NONE
	for key: Vector2i in pins.duplicate():
		if not state.units[key.x].alive():
			pins.erase(key)
	field.follow(actor)
	if pause_pending:
		pause_pending = false
		menu_requested.emit()
		return
	if by_cpu(actor.side):
		change(Phase.PLAY)
		message = "CPU  ·  "+unit_name(actor)
		scheduler.start(state,actor.serial,0.45/speed)
		return
	sound.emit("turn_ready")
	routes = Movement.routes(state,actor,field.zoc_stops)
	commands = {}
	for cmd: Dictionary in Actions.legal_actions(state,actor.serial,routes.stops):
		if not commands.has(cmd.dest):
			commands[cmd.dest] = []
		commands[cmd.dest].append(cmd)
	change(Phase.MOVE)

func change(step: Phase) -> void:
	if step in [Phase.SUMMON,Phase.SPELL,Phase.DISMISS]:
		sound.emit("ui_open")
	if step==Phase.DISMISS:
		dismiss_from = phase
	phase = step
	analysis_menu = false
	selected_unit = -1
	inspected = -1
	field.located = -1
	if step==Phase.PLAY:
		layer = Grid.NONE
		peek = Grid.NONE
	field.facing = step==Phase.FACE
	field.ghost = Grid.NONE
	field.losses.clear()
	field.friendly.clear()
	field.path.clear()
	field.summoning = step==Phase.SUMMON or (step==Phase.TARGET and before_target==Phase.SUMMON)
	field.invalid.clear()
	aim = Grid.NONE
	forecast.clear()
	favorable = false
	cache.clear()
	field.area.clear()
	field.reach.clear()
	field.targets = {}
	if step in [Phase.MOVE,Phase.DISMISS]:
		field.state = state
		field.active = actor
		field.destination = Grid.NONE
		field.stops = commands if step == Phase.MOVE else {}
		if step == Phase.DISMISS:
			for u: Unit in Timeline.economy(state,actor.side).living:
				field.targets[u.pos] = u.serial
	else:
		if step != Phase.PLAY:
			field.state = draft
			field.active = draft.units[actor.serial]
			field.active.facing = actor.facing if field.destination==actor.pos else Hex.direction(routes.previous[field.destination],field.destination)
		field.stops = {}
	if step not in [Phase.PLAY,Phase.MOVE,Phase.DISMISS] and actor.pos!=field.destination:
		field.ghost = actor.pos
	if step==Phase.ACTION:
		options = matches("attack","")
		effect = actor.basic()
		field.targets = options
	elif step==Phase.FACE:
		highlight_area(Grid.NONE)
		if pending.has("target") and pending.target!=null:
			field.path.assign([field.destination,pending.target])
			var victim := draft.at(pending.target)
			if victim:
				field.selected = victim.serial
	elif step==Phase.TARGET:
		field.targets = options
		if not effect.is_empty():
			A.project(draft,field.active,effect,field.reach,{},false)
	if field.summoning:
		hud.preview_summon("")
	field.refresh()
	if step!=Phase.PLAY:
		update_layers()
		if field.hover==Grid.NONE:
			inspect(Grid.NONE)
		else:
			field.point(Grid.NONE)
	else:
		field.point(Grid.NONE)
		field.overlays.clear()
	layout()

func confirm_dismiss() -> void:
	if dismiss_id<0:
		return
	scheduler.cancel()
	var dest := draft.units[actor.serial].pos if dismiss_from==Phase.ACTION else Grid.NONE
	var result := session.submit({"kind":"dismiss","actor":actor.serial,"target":dismiss_id})
	dismiss_id = -1
	if result.ok:
		sound.emit("dismiss")
		await play_dialogue(result.events)
		if state.winner != State.ONGOING:
			conclude(result.events)
			return
		next_turn()
		if dest!=Grid.NONE:
			select_cell(dest)
	else:
		layout()

func select_cell(p: Vector2i) -> void:
	if settings or dismiss_id>=0 or phase in [Phase.PLAY,Phase.SETUP,Phase.END]:
		return
	if inspected>=0:
		inspected = -1
		layout()
		return
	if analysis_menu:
		analysis_menu = false
		layout()
		return
	if phase == Phase.DISMISS and field.targets.has(p):
		dismiss_id = field.targets[p]
		layout()
	elif phase==Phase.FACE and p!=Grid.NONE:
		commit_action(Hex.direction(field.destination,p) if p!=field.destination else field.active.facing)
	elif phase == Phase.MOVE and commands.has(p):
		field.destination = p
		draft = state.clone()
		draft.units[actor.serial].pos = p
		change(Phase.ACTION)
	elif phase == Phase.ACTION and options.has(p):
		if aim == p or click_attack:
			execute(options[p])
		else:
			arm(p)
	elif phase == Phase.TARGET and options.has(p):
		pending = options[p]
		change(Phase.FACE)
	elif phase == Phase.ACTION and aim != Grid.NONE:
		disarm()
		var occupant := field.state.at(p)
		selected_unit = occupant.serial if occupant else -1
	elif field.state.at(p):
		selected_unit = field.state.at(p).serial
		hud.queue_redraw()

func arm(p: Vector2i) -> void:
	aim = p
	var foe := field.state.at(p)
	if foe:
		selected_unit = foe.serial
	highlight_area(p)
	hud.queue_redraw()

func disarm() -> void:
	aim = Grid.NONE
	highlight_area(Grid.NONE)
	hud.queue_redraw()

func matches(kind: String, id: String) -> Dictionary:
	var result: Dictionary = {}
	for cmd: Dictionary in commands[field.destination]:
		if cmd.kind == kind and cmd.get("id","") == id:
			result[cmd.get("target")] = cmd
	return result

func choose(kind: String, id: String) -> void:
	var choices := matches(kind,id)
	if choices.is_empty():
		return
	options = choices
	before_target = phase
	effect = {}
	if kind == "cast":
		effect = B.spells[id]
	elif kind == "attack":
		effect = actor.basic()
	auto_target = options.has(null) or effect.get("mode",-1) == 4
	if auto_target:
		pending = options.values()[0]
		change(Phase.FACE)
	else:
		change(Phase.TARGET)

func highlight_area(p: Vector2i) -> void:
	if phase not in [Phase.ACTION,Phase.TARGET,Phase.FACE]:
		return
	field.area.clear()
	field.friendly.clear()
	field.losses.clear()
	forecast.clear()
	favorable = false
	var center: Variant = pending.get("target") if phase == Phase.FACE else p
	if phase != Phase.FACE and not options.has(center):
		field.dirty = true
		return
	var preview := session.preview(pending if phase == Phase.FACE else options[center])
	var copy: State = preview.state
	if phase == Phase.FACE:
		field.active.facing = copy.units[actor.serial].facing
	if center == null:
		if effect.get("mode",-1) == 5:
			for event: Dictionary in preview.result.events:
				if event.type == "hp" and event.unit != actor.serial:
					field.area.append(copy.units[event.unit].pos)
				elif event.type == "water":
					for q: Vector2i in field.tiles:
						if copy.board.tile(q) != state.board.tile(q):
							field.area.append(q)
	elif options.has(center):
		if effect.get("radius",0) > 0:
			for q: Vector2i in field.tiles:
				if Combat.reaches(draft,center,q,effect,true):
					field.area.append(q)
		else:
			field.area.append(center)
	if preview.result.ok:
		predict(center,preview.result.events,copy)
	field.dirty = true

func predict(center: Variant, hits: Array, copy: State) -> void:
	if effect.get("kind",-1)==2 and not hits.any(func(e: Dictionary) -> bool: return e.type=="status"):
		var existing := draft.at(center)
		hits.append({"type":"status","unit":existing.serial,"mask":existing.flags&7,"remaining":existing.remaining})
	var shown: Dictionary = {}
	for e: Dictionary in hits:
		if e.type not in ["hp","status"]:
			continue
		var victim: Unit = draft.units[e.unit]
		# A spell and the landing tile can both change the actor's HP.
		if e.type=="hp":
			if shown.has(e.unit):
				continue
			shown[e.unit] = true
			e.hp = copy.units[e.unit].hp
			e.delta = e.hp - victim.hp
			if e.unit==actor.serial and (effect.is_empty() or victim.pos not in field.area):
				# Landing damage has no attack angle or affinity.
				if e.delta<0:
					field.losses[e.unit] = -e.delta
				if e.delta!=0 and not effect.is_empty():
					e.affinity = "neutral"
					forecast.append(e)
				continue
		if e.type=="hp" and e.delta<0:
			field.losses[e.unit] = -e.delta
			if state.allied(victim.side,actor.side):
				field.friendly[victim.pos] = true
		var key := Combat.affinity(actor.element(),victim.element())
		e.affinity = key
		if effect.kind==0:
			if key=="strong":
				favorable = true
			if effect.radius==0:
				var direction := Hex.direction(victim.pos,draft.units[actor.serial].pos)
				var angle := posmod(direction-victim.facing,6)
				var bonus: int = B.facing[victim.facing][direction]
				e.angle = mini(angle,6-angle)
				e.bonus = bonus
			e.terrain = B.terrain[draft.board.tile(victim.pos)].damage_pct
		forecast.append(e)

func restart() -> void:
	if setup():
		begin()

func commit_action(facing: int) -> void:
	if phase != Phase.FACE:
		return
	var cmd: Dictionary = pending.duplicate()
	cmd.facing = facing
	execute(cmd)

func execute(cmd: Dictionary) -> void:
	tutorial = ""
	var old := state.clone()
	var result := session.commit(cmd)
	if not result.ok:
		sound.emit("ui_error")
		change(Phase.MOVE)
		return
	var spell_area: Array[Vector2i] = field.area.duplicate()
	# Until the move finishes, the field must not build newly summoned pieces.
	field.state = old
	field.active = null
	field.destination = Grid.NONE
	change(Phase.PLAY)
	if result.events[0].type=="move" and field.land:
		await animate_move(result.events[0])
	if actor.master() and cmd.kind in ["attack","cast"]:
		await play_dialogue(result.events,true)
	result = session.resolve()
	if by_cpu(actor.side) and cmd.kind=="cast":
		for event: Dictionary in result.events:
			if event.type in ["hp","status"]:
				spell_area.append(state.units[event.unit].pos)
			elif event.type=="water":
				for p: Vector2i in field.tiles:
					if state.board.tile(p)!=old.board.tile(p):
						spell_area.append(p)
	await animate(old,result.events,spell_area)
	await play_dialogue(result.events)
	if state.winner != State.ONGOING:
		conclude(result.events)
	else:
		next_turn()

# The battle just ended, after an action, a dismissal or time passing (#55).
func conclude(events: Array) -> void:
	phase = Phase.END
	objective_end = {}
	for event: Dictionary in events:
		if event.type=="end" and event.has("objective"):
			objective_end = event
	if campaign:
		finished.emit(state.winner==0)
	else:
		outcome.emit("defeat" if cpu[state.winner] and not cpu[1-state.winner] else "victory")
		layout()

# Remain in PLAY until every matching exchange has finished, including on CPU turns.
func play_dialogue(events: Array, before_strike: bool = false) -> void:
	if dialogue.entries.is_empty():
		return
	var lens := field.lens
	var target := lens.target if lens else Vector3.ZERO
	var following := lens.following if lens else Vector3.ZERO
	var distance := lens.distance if lens else 0.0
	var focus := field.focus_unit
	for entry: Variant in dialogue.entries:
		if not entry is Dictionary or not entry.get("id") is String or entry.id.strip_edges().is_empty() or entry.id in fired:
			continue
		if not entry.get("when") is Dictionary or not entry.get("lines") is Array:
			continue
		if (entry.when.get("type")=="attack")!=before_strike:
			continue
		var pos := dialogue.subject(state,actor,entry.when,events)
		if pos==Grid.NONE:
			continue
		var lines := campaign.localized(entry.lines,lang)
		if lines.is_empty():
			continue
		if before_strike:
			field.state = state
			field.refresh()
		fired.append(entry.id)
		# Battle dialogue unlocks as it plays (#86); new creatures join the next battle.
		var unlocks: Variant = B.integers(entry.get("unlocks"))
		if unlocks is Dictionary:
			var words := campaign.notice(unlocks,campaign.unlock(unlocks),lang)
			if not words.is_empty():
				lines[0].notice = words
		exchange = lines
		line_index = 0
		dialogue_focus = pos
		dialogue_other = dialogue.partner(state,entry.when)
		if lens:
			lens.distance = distance
		# An entry's camera names the unit to look at instead of the trigger.
		var aimed := dialogue.camera_target(state,entry)
		if aimed!=Grid.NONE:
			dialogue_focus = aimed
			dialogue_other = Grid.NONE
		var unit := state.at(dialogue_focus)
		field.focus_unit = unit.serial if unit else -1
		field.stop_camera()
		hud.zones.clear()
		if phase!=Phase.PLAY:
			field.refresh()
			change(Phase.PLAY)
		else:
			layout()
		await exchange_finished
	if exchange.is_empty():
		return
	exchange.clear()
	hud.zones.clear()
	field.focus_unit = focus
	layout()
	dialogue_focus = Grid.NONE
	if lens:
		lens.distance = distance
		lens.target = target
		lens.following = following
		lens.update_pose()

func advance_dialogue(skip: bool = false) -> void:
	sound.emit("ui_cancel" if skip else "dialogue_advance")
	if skip or line_index+1==exchange.size():
		exchange_finished.emit()
	else:
		line_index += 1
		hud.queue_redraw()

func animate_move(e: Dictionary) -> void:
	var rate := speed if by_cpu(actor.side) else 1
	field.refresh()
	var motion: Tween = create_tween().set_speed_scale(rate)
	field.rate = rate
	var previous: Vector2i = e.from
	var movement: int = B.creatures.get(actor.id,{}).get("movement",B.tuning.master_movement)
	for p: Vector2i in e.path:
		motion.tween_callback(sound.emit.bind(Cues.step(movement)))
		motion.tween_method(field.hop.bind(e.unit,previous,p),0.0,1.0,0.16)
		previous = p
	await motion.finished
	field.rate = 1.0

func animate(old: State, events: Array, spell_area: Array[Vector2i] = []) -> void:
	var rate := speed if actor and by_cpu(actor.side) else 1
	var messages := play_events(old,events,spell_area)
	layout()
	message = "   ·   ".join(messages)
	var tween: Tween = create_tween().set_speed_scale(rate)
	field.rate = rate
	tween.tween_method(redraw_effects,0.0,1.0,0.72 if not field.pulses.is_empty() or not field.effects.is_empty() or messages.size()>1 else 0.32)
	await tween.finished
	field.rate = 1.0
	field.finish()

func play_events(old: State, events: Array, spell_area: Array[Vector2i] = []) -> PackedStringArray:
	var messages: PackedStringArray = []
	var attacker := 0
	var healing_cast := false
	var healed: Array[Vector2i] = []
	for e: Dictionary in events:
		match e.type:
			"action":
				if e.kind in ["attack","cast"]:
					attacker = actor.element()
				if e.kind=="attack":
					sound.emit(Cues.attack(actor.basic().mode))
				elif e.kind=="cast":
					# Healing casts share the cue with the first actual HP gain.
					var cue := Cues.spell(B.spells[e.id].kind,attacker)
					healing_cast = cue == Cues.HEAL
					if not healing_cast:
						sound.emit(cue)
				if by_cpu(actor.side):
					messages.append(message)
			"hp":
				if e.delta == 0:
					continue
				var unit: Unit = state.units[e.unit]
				if e.delta<0:
					sound.emit(Cues.hit(attacker,unit.element()))
				else:
					if healed.is_empty():
						sound.emit(Cues.HEAL)
					if not healed.has(unit.pos):
						healed.append(unit.pos)
				add_fx(unit.pos,"%+d" % e.delta,Style.c("b") if e.delta<0 else Style.c("gain"),e.unit)
			"status","expiry":
				add_fx(state.units[e.unit].pos,word("status",e.get("mask",0)),Style.c("spread"),e.unit)
			"capture":
				add_fx(e.pos,term("claimed"),Style.side(e.side))
			"summon":
				sound.emit("summon")
				if first_summon:
					tutorial = "first"
					first_summon = false
				add_fx(state.units[e.unit].pos,term("summon"),Style.c("summon"),e.unit)
			"death":
				sound.emit("master_death" if state.units[e.unit].master() else "unit_death")
				add_fx(state.units[e.unit].pos,term("fallen"),Style.c("paper"),e.unit)
			"sat":
				if e.level>old.units[e.unit].level:
					sound.emit("level_up")
				add_fx(state.units[e.unit].pos,term("experience")+" %+d" % e.gain,Style.c("gain"),e.unit)
			"hour","finish":
				var side: int = e.side if e.type == "hour" else state.units[e.unit].side
				if e.type=="hour":
					sound.emit("hour_chime")
					sound.emit("mp_upkeep")
					hud.hour(side,old.mp[side],e.mp)
				if old.mp[side] != e.mp:
					messages.append("%s %s %+d" % [side_name(side),term("mp"),e.mp-old.mp[side]])
					old.mp[side] = e.mp
			"clock":
				messages.append("%02d:%02d" % [e.clock/60%24,e.clock%60])
			"period":
				tutorial = "cycle"
				messages.append(word("light",e.period))
			"water":
				sound.emit("tide_change")
				messages.append(term("water")+" %+d" % e.offset)
	if healing_cast:
		# The preview can include full-HP targets. Pulse only actual gains.
		if field.instant:
			spell_area = []
		else:
			spell_area = healed.filter(spell_area.has)
	field.play(state,events,spell_area)
	return messages

func redraw_effects(t: float) -> void:
	field.progress = t
	if not field.pulses.is_empty():
		field.dirty = true
	field.queue_redraw()

func add_fx(p: Vector2i, value: String, color: Color, unit: int = -1) -> void:
	var row: int = 0
	for fx: Dictionary in field.effects:
		if fx.pos == p:
			row += 1
	var item: Dictionary = {"pos":p,"text":value,"color":color,"row":row,"unit":unit}
	field.effects.append(item)

func title_for(cmd: Dictionary) -> String:
	match cmd.kind:
		"attack": return classes[actor.id].weapon[lang] if actor.master() else names[actor.id].attack_name[lang]
		"cast": return spells[cmd.id].name[lang] if actor.master() or actor.skills.size()>1 else names[actor.id].skill_name[lang]
		"summon": return names[cmd.id].name[lang]
		_: return term("wait")

func reason(id: String) -> String:
	if state.mp[actor.side]<B.creatures[id].summon_mp:
		return term("poor")
	return term("blocked") if matches("summon",id).is_empty() else ""

func can_use(kind: String) -> bool:
	for cmd: Dictionary in commands[field.destination]:
		if cmd.kind==kind:
			return true
	return false

func action(number: int) -> void:
	match number:
		1: choose("attack","")
		2:
			if actor.skills.is_empty():
				return
			# Masters and creatures with several skills pick from the spell list.
			if actor.master() or actor.skills.size()>1:
				change(Phase.SPELL)
			else:
				choose("cast",actor.skills[0])
		3:
			if actor.master() and can_use("summon"):
				scroll = 0
				summon_tab = 0
				change(Phase.SUMMON)
		4: choose("wait" if actor.pos==field.destination else "move","")

# Third parties play by the CPU unless the map hands them to the allied
# player ("controlled": true); then they follow that player's setting.
func by_cpu(side: int) -> bool:
	if side<2:
		return cpu[side]
	var team: Dictionary = state.teams[side-2]
	return not team.get("controlled",false) or cpu[team.allied]

# "P1", "P2" or the third-party word. Empty when the theme hides side
# numbers ("hud": {"side_numbers": false}) or leaves player_number empty.
# A third party in its ally's colors ("color": "side") takes the ally's label.
func side_label(side: int) -> String:
	if side>=2 and Style.shown_side(side)<2:
		side = Style.shown_side(side)
	if side>=2:
		return term("third_party")
	var number := term("player_number")
	if not Style.side_numbers or number.is_empty():
		return ""
	return number%(side+1) if number.contains("%d") else number

# The end banner. The wins term takes the winner's number (%d) or, for themes
# without side numbers, the winner's name (%s); with neither it is shown as written.
func winner_text() -> String:
	var line := term("wins")
	if line.contains("%s"):
		return line%side_name(state.winner)
	return line%(state.winner+1) if line.contains("%d") else line

# Without side numbers both masters may share a name, so the banner takes the
# winner's colour; with numbers it stays as before.
func winner_key() -> String:
	return "paper" if side_label(state.winner) else Style.side_key(state.winner)

# Text with the side label in front, or alone when side numbers are hidden.
func with_side(side: int, text: String, gap: String = "  ") -> String:
	var label := side_label(side)
	return text if label.is_empty() else label+gap+text

# The side label, or the side's master's name when side numbers are hidden.
func side_name(side: int) -> String:
	var label := side_label(side)
	return unit_name(state.units[side]) if label.is_empty() else label

func center_actor() -> void:
	var now := Time.get_ticks_msec()
	focus(actor.side if now-last_space<360 else actor.serial)
	last_space = now

func focus(id: int) -> void:
	if phase==Phase.PLAY:
		return
	selected_unit = id
	field.point(Grid.NONE)
	field.follow(field.state.units[id],true)

func back() -> void:
	sound.emit("ui_open" if phase==Phase.MOVE and not settings and inspected<0 and not analysis_menu and dismiss_id<0 else "ui_close")
	if settings:
		settings = false
	elif dismiss_id>=0:
		dismiss_id = -1
	elif inspected>=0:
		inspected = -1
	elif analysis_menu:
		analysis_menu = false
	else:
		match phase:
			Phase.MOVE: settings = true
			Phase.DISMISS:
				if dismiss_from==Phase.ACTION:
					field.destination = draft.units[actor.serial].pos
				change(dismiss_from)
			Phase.ACTION:
				if aim!=Grid.NONE:
					disarm()
					selected_unit = -1
				else:
					change(Phase.MOVE)
			Phase.SPELL,Phase.SUMMON: change(Phase.ACTION)
			Phase.TARGET: change(before_target)
			Phase.FACE: change(before_target if auto_target else Phase.TARGET)
	layout()

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and field:
		held = -1
		field.dragging = false
		if field.state:
			update_hold()

func _input(event: InputEvent) -> void:
	if not exchange.is_empty() and not event is InputEventKey:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
		if phase==Phase.MOVE and not settings and inspected<0 and not analysis_menu and not hud._has_point(event.position/hud.scale) and field.state.at(field.hover) and subject()!=actor.serial:
			selected_unit = subject()
			analysis_menu = true
			layout()
		else:
			back()
	if not event is InputEventKey or event.echo:
		return
	var k: int = event.keycode
	if k in [KEY_SHIFT,KEY_ALT] and phase not in [Phase.PLAY,Phase.END,Phase.SETUP]:
		held = (A.THREAT if k==KEY_ALT else A.MOVE_ATK) if event.pressed else -1
		update_hold()
		return
	if event.pressed:
		if phase==Phase.SETUP and k not in [KEY_L,KEY_ESCAPE]:
			return
		if is_inside_tree():
			get_viewport().set_input_as_handled()
		key(k,event.shift_pressed)

func key(k: int, shift: bool = false) -> void:
	if not exchange.is_empty():
		if k in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_ESCAPE]:
			advance_dialogue(k==KEY_ESCAPE)
		return
	if k in [KEY_ESCAPE,KEY_F10] and phase==Phase.PLAY:
		pause_pending = menu_requested.get_connections().size()>0
		return
	if k==KEY_ESCAPE and phase==Phase.SETUP:
		menu_requested.emit()
		return
	if k==KEY_L:
		toggle()
		return
	if phase in [Phase.SETUP,Phase.PLAY,Phase.END]:
		return
	if k==KEY_ESCAPE or (k==KEY_F10 and settings):
		back()
		return
	if dismiss_id>=0:
		if k==KEY_ENTER:
			confirm_dismiss()
		return
	if k==KEY_F10:
		sound.emit("ui_open")
		settings = true
		layout()
	if settings:
		return
	if phase==Phase.ACTION and aim!=Grid.NONE and k==KEY_ENTER and inspected<0 and not analysis_menu:
		execute(options[aim])
		return
	if k==KEY_H:
		hud.collapsed = not hud.collapsed
	elif k==KEY_M:
		hud.expanded = not hud.expanded
	elif k==KEY_R:
		field.rotate_board()
	elif k==KEY_F:
		field.fit(true)
	elif k==KEY_P:
		pin()
	elif k==KEY_C:
		clear_analysis()
	elif shift and k in [KEY_A,KEY_G]:
		held = -1
		update_hold()
		analyze(A.ATTACK if k==KEY_A else A.MAGIC)
	elif phase==Phase.FACE and inspected<0 and not analysis_menu and k in [KEY_A,KEY_Q,KEY_W,KEY_D,KEY_S,KEY_E,KEY_ENTER,KEY_SPACE]:
		var index: int = [KEY_A,KEY_Q,KEY_W,KEY_D,KEY_E,KEY_S].find(k)
		commit_action((index+3)%6 if index>=0 and field.lens and field.lens.sign_x<0 else index)
	elif k==KEY_SPACE:
		center_actor()
	elif k in [KEY_V,KEY_E,KEY_I,KEY_T,KEY_A,KEY_G,KEY_Q,KEY_TAB]:
		analyze([KEY_V,-1,-1,KEY_E,KEY_I,KEY_T,KEY_A,KEY_G,KEY_Q,KEY_TAB].find(k))
	elif inspected<0 and not analysis_menu:
		if k==KEY_X and actor.master() and phase in [Phase.MOVE,Phase.ACTION] and not Timeline.economy(state,actor.side).living.is_empty():
			change(Phase.DISMISS)
		elif phase==Phase.MOVE and k==KEY_S:
			select_cell(actor.pos)
		elif phase==Phase.ACTION and k>=KEY_1 and k<=KEY_4:
			action(k-KEY_1+1)
		elif phase==Phase.SPELL and k>=KEY_1 and k<KEY_1+actor.skills.size():
			choose("cast",actor.skills[k-KEY_1])
	hud.queue_redraw()
