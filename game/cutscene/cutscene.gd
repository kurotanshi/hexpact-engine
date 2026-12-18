extends "../battle/painter.gd"

# Plays one scene script on the stage's own battle map: same terrain, light,
# camera and motion sheets as the battle, without the battle overlays.
# Lines are read from the dialogue file, so the text has one source.

const SceneScript = preload("scene_script.gd")
const Campaign = preload("../campaign.gd")
const State = preload("res://core/battle_state.gd")
const Board = preload("res://core/battle_map.gd")
const Unit = preload("res://core/unit.gd")
const Hex = preload("res://core/hex.gd")
const Grid = preload("../battle/grid.gd")
const Terrain = preload("../battle/terrain.gd")
const Lens = preload("../battle/lens.gd")
const Piece = preload("../battle/piece.gd")
const Scenery = preload("../battle/scenery.gd")
const Field = preload("../battle/field.gd")
const Weather = preload("../battle/weather.gd")
const StageObject = preload("../battle/stage_object.gd")
const MapDecor = preload("../battle/map_decor.gd")
# Height of the button row (log, auto, fast, skip) across the top.
const CONTROLS := 64.0

signal finished
signal advanced
signal chose(option: int)

const STEP_TIME := 0.34
const RUN_TIME := 0.2
const MOTION_TIME := 0.72
const EMOTE_TIME := 1.6
const TYPE_RATE := 40.0
const FAST := 4.0
# Playback speed while a skip runs ahead to a choice.
const RUSH := 50.0
const TITLE_TIME := 4.0
const WITHER_TIME := 1.2
const GEM_COLORS := ["base_color","side_color","tip_color"]
# Depth of field in cutscenes (#75): "cast" keeps everyone on stage sharp,
# "speaker" only the one talking, "off" none. The player's depth setting
# still turns it off entirely.
const FOCUS_STYLES: Array[String] = ["cast","speaker","off"]
const FOCUS_RATE := 6.0
# A span wide enough that nothing blurs: a "focus" beat with mode "off" blends
# toward it, then turns depth of field off.
const FOCUS_OPEN := Vector4(0.0,1000.0,0.5,2.0)

var story: Campaign
var stage_index: int
var phase: String
var lang := "zh"
var depth := true
var focus_style := "cast"
var focus_now := Vector4.ZERO
var focus_set := false
# A script's "focus" beat (#80) holds until the next one or the scene's end:
# a mode in place of the theme's, and names to keep sharp.
var shot_focus := ""
var focus_on: Array[String] = []
var focus_from := Vector4.ZERO
var focus_time := 0.0
var focus_progress := 0.0
var scene: Dictionary
var lines: Array = []
var board: Board
var light: State
var view: SubViewport
var lens: Lens
var land: Terrain
var backdrop: Scenery
# The scenery set the stage's battle uses; shared with the battle's detail setting.
var look_id := ""
var decor := 2
var last_camera := Transform3D()
var last_view := Vector2i.ZERO
var close: float
var actors: Dictionary = {}
# Placed objects by id: the map's own and any a "place" beat added.
var things: Dictionary = {}
var decor_layer: MapDecor
var ghosts: Array[Piece] = []
var emotes: Array[Dictionary] = []
var line: Dictionary = {}
var shown := 0.0
var settled := 0.0
var waiting := false
var auto := false
var fast := false
var held := false
var done := false
var veil := 1.0
# The flashback tone over the field ("filter"), hidden until a script asks for it.
var tone: ColorRect
# Rain, snow or fog over the field, from the map or a "weather" beat.
var weather: Weather
# The button row and the log, above the tone so they always keep their colors.
var controls: Controls
var tone_values := {"gray":0.0,"sepia":0.0,"vignette":0.0}
var shaking := 0.0
var spotlight := ""
# Shared with the battle settings. Reduced motion holds figures, the ground and
# the camera still; speed plays every timed step and each frame clock faster.
var speed := 1:
	set(value):
		speed = clampi(value,1,4)
# The advisor floats beside the hero.
var advisor_sprite: Sprite3D
var advisor_sprite_shown := false
var companion: Dictionary
var clips: Array[Tween] = []
var history: Array[Dictionary] = []
# A line's options while it waits for the player (#81), and the highlighted one.
var choices: Array[Dictionary] = []
var choice_focus := 0
# Lines whose unlocks were given in this scene (#86); a line that shows a
# notice keeps its words and what they name.
var granted := {}
# Skipping with a choice still ahead runs the rest quickly up to that choice.
var rushing := false
var beat_at := 0
var reading := false
var scroll := 0

# Returns false when the stage has no playable script for this phase, so the
# caller can fall back to the portrait dialogue.
func prepare(campaign: Campaign, index: int, which: String, language: String, depth_on: bool) -> bool:
	story = campaign
	stage_index = index
	phase = which
	lang = language
	depth = depth_on
	var stage: Dictionary = Campaign.stages[index]
	board = campaign.stage_board(index)
	scene = SceneScript.read(stage.id,which)
	if scene.is_empty():
		return false
	lines = Style.Pack.dictionary("dialogue/%s.json" % stage.id).get(which,[])
	var problems := SceneScript.check(scene,lines,board,Campaign.masters)
	if not problems.is_empty():
		push_warning("%s %s: %s" % [stage.id,which,"; ".join(problems)])
		return false
	return true

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	view = SubViewport.new()
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	lens = Lens.new()
	view.add_child(lens)
	lens.configure()
	focus_style = focus_style_of(Style.Pack.config.get("cutscene_focus"))
	var screen := TextureRect.new()
	screen.texture = view.get_texture()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.material = lens.post
	screen.mouse_filter = MOUSE_FILTER_IGNORE
	screen.show_behind_parent = true
	add_child(screen)
	screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Weather belongs to the field, so a flashback tone covers it too.
	weather = Weather.new()
	weather.still = instant
	add_child(weather)
	weather.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Drawn after the field and before the words, so lines keep their colors.
	tone = ColorRect.new()
	tone.material = ShaderMaterial.new()
	tone.material.shader = preload("filter.gdshader")
	tone.mouse_filter = MOUSE_FILTER_IGNORE
	tone.show_behind_parent = true
	tone.visible = false
	add_child(tone)
	tone.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	controls = Controls.new()
	controls.scene = self
	controls.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(controls)
	controls.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	light = State.new()
	light.board = board
	light.clock = SceneScript.clock(str(scene.get("clock","")),board.start_time)
	light.fixed_period = SceneScript.fixed_period(scene,board)
	# The same set as the battle that follows: stage, then map, then theme default.
	var stage: Dictionary = Campaign.stages[stage_index] if stage_index<Campaign.stages.size() else {}
	look_id = Style.Pack.choose_scenery(Field.SETS,[stage.get("scenery"),board.scenery])
	var look: Dictionary = Field.SETS.sets.get(look_id,{})
	var tiles := Grid.cells(board)
	land = Terrain.new()
	view.add_child(land)
	land.build(board,tiles,look)
	land.instant = instant
	decor_layer = MapDecor.new()
	land.add_child(decor_layer)
	decor_layer.build(board)
	backdrop = Scenery.new()
	backdrop.decor = decor
	view.add_child(backdrop)
	backdrop.build(board,tiles,look)
	weather.show_kind(Weather.kind_of(board.weather,"map"))
	lens.night_light = look.get("night_light",[])
	lens.light(light)
	# Night lights in the vista as in the battle: full at night, partly lit at dawn and dusk.
	backdrop.night = [0.45,0.0,1.0][clampi(light.period(),0,2)]
	resized.connect(resize_view)
	resize_view()
	make_advisor_sprite()
	for entry: Dictionary in StageObject.read(board):
		add_thing(entry,StageObject.facing_to(StageObject.cell(entry.at),StageObject.cell(entry.get("face"))))
	var cast: Dictionary = scene.get("cast",{})
	for id: String in cast:
		var entry: Dictionary = cast[id]
		spawn(id,SceneScript.cell(entry.at))
		if entry.has("face"):
			turn(id,entry.face)
	run.call_deferred()

func _exit_tree() -> void:
	Engine.time_scale = 1.0

func resize_view() -> void:
	if size.x<=0 or size.y<=0:
		return
	var native := size*get_viewport().get_stretch_transform().get_scale()
	view.size = Vector2i(native.round()).max(Vector2i(2,2))
	lens.ratio = Vector2(view.size)/size
	# Frame the action between the control buttons and the dialogue box.
	lens.safe = Rect2(0,CONTROLS,size.x,maxf(size.y*0.4,size.y-BOX-28)-CONTROLS)
	if close<=0.0:
		lens.fit(board.size,size)
		close = lens.distance
	else:
		lens.pixels = size
		lens.update_pose()

# --- Running the script ---------------------------------------------------

func run() -> void:
	# The camera needs the laid-out size before the first shot.
	while close<=0.0:
		await get_tree().process_frame
		resize_view()
	var beats: Array = scene.get("beats",[])
	var start := 0
	# Opening camera cuts, filters and weather happen behind the fade.
	while start<beats.size() and beats[start].get("do") in ["camera","filter","weather","focus"] and float(beats[start].get("time",1.0))<=0.0:
		perform(beats[start])
		start += 1
	# A script that opens on black keeps the field hidden from the first frame.
	var dark: bool = start<beats.size() and beats[start].get("do")=="fade" and beats[start].get("to","black")=="black"
	if not dark:
		await fade(0.0,0.7)
	for i: int in range(start,beats.size()):
		if done:
			return
		beat_at = i
		var beat: Dictionary = beats[i]
		if beat.get("nowait",false):
			perform(beat)
		else:
			await perform(beat)
	if done:
		return
	await fade(1.0,0.6)
	close_scene()

func perform(beat: Dictionary) -> void:
	match str(beat.do):
		"fade":
			await fade(1.0 if beat.get("to","black")=="black" else 0.0,float(beat.get("time",0.6)))
		"camera":
			await camera(beat)
		"filter":
			await filter(beat)
		"weather":
			await change_weather(beat)
		"focus":
			await set_focus(beat)
		"place":
			await place_thing(beat)
		"slide":
			await slide_thing(beat)
		"remove":
			await remove_thing(str(beat.id))
		"enter":
			await enter(beat)
		"walk","leave":
			await walk(beat)
		"face":
			turn(str(beat.who),beat.to)
		"act":
			await act(beat)
		"emote":
			emotes.append({"who":str(beat.who),"icon":str(beat.icon),"age":0.0})
			await pause(0.5)
		"summon":
			await summon(beat)
		"dismiss":
			await dismiss(str(beat.who))
		"sparkle":
			sparkle(spot(beat.at))
			await pause(0.3)
		"shake":
			shaking = 0.0 if instant else float(beat.get("time",0.4))
			await pause(shaking)
		"wait":
			await pause(float(beat.time))
		"say":
			await say(beat)
		"tide":
			tide(int(beat.level))
			await pause(0.6)
		"wither":
			wither(SceneScript.cell(beat.at))
			await pause(0.4)

# Every timed step goes through here so the log can hold the scene still.
func clip() -> Tween:
	var tween := create_tween().set_speed_scale(RUSH if rushing else speed)
	clips.append(tween)
	tween.finished.connect(func() -> void: clips.erase(tween))
	return tween

func hold(still: bool) -> void:
	for tween: Tween in clips:
		if tween.is_valid():
			if still:
				tween.pause()
			else:
				tween.play()

# Tween-based waits die with this node, so a skipped scene never resumes.
func pause(time: float) -> void:
	var tween := clip()
	tween.tween_interval(time)
	await tween.finished

# Tones the field gray or sepia, with an optional vignette, until the next
# filter or the end of the scene. "none" brings the colors back. With
# "dialogue" the tone also covers the lines, portraits, emotes and title.
func filter(beat: Dictionary) -> void:
	var to := str(beat.get("to","none"))
	if to!="none":
		tone.show_behind_parent = not beat.get("dialogue",false)
	var strength := float(beat.get("strength",1.0)) if to!="none" else 0.0
	var goal := {"gray":strength if to=="gray" else 0.0,"sepia":strength if to=="sepia" else 0.0,
		"vignette":float(beat.get("vignette",0.0)) if to!="none" else 0.0}
	var start := tone_values.duplicate()
	var blend := func(f: float) -> void:
		for key: String in goal:
			tone_values[key] = lerpf(start[key],goal[key],f)
			tone.material.set_shader_parameter(key,tone_values[key])
	tone.visible = true
	var time := float(beat.get("time",0.6))
	if instant or time<=0.0:
		blend.call(1.0)
	else:
		var tween := clip()
		tween.tween_method(blend,0.0,1.0,time)
		await tween.finished
	tone.visible = tone_values.values().any(func(v: float) -> bool: return v>0.0)

# Rain, snow or fog fades in over the field, or "none" clears it. The new
# weather replaces the old one; the next scene starts from the map's own.
func change_weather(beat: Dictionary) -> void:
	var goal := Weather.goal(str(beat.to),float(beat.get("strength",1.0)))
	var start: Dictionary = weather.values.duplicate()
	var blend := func(f: float) -> void:
		var mixed := {}
		for key: String in goal:
			mixed[key] = lerpf(start[key],goal[key],f)
		weather.apply(mixed)
	var time := float(beat.get("time",1.0))
	if instant or time<=0.0:
		blend.call(1.0)
		return
	var tween := clip()
	tween.tween_method(blend,0.0,1.0,time)
	await tween.finished

func fade(to: float, time: float) -> void:
	var tween := clip()
	tween.tween_property(self,"veil",to,time)
	await tween.finished

func camera(beat: Dictionary) -> void:
	var to: Variant = beat.get("to","overview")
	var goal := lens.extent*0.5
	var distance := lens.fitted
	if not (to is String and to=="overview"):
		goal = spot(to)
		distance = clampf(close*float(beat.get("zoom",1.0)),10.0,lens.fitted*1.25)
	var time := float(beat.get("time",1.0))
	if instant or time<=0.0:
		frame(1.0,goal,distance,goal,distance)
		return
	var tween := clip().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(frame.bind(lens.target,lens.distance,goal,distance),0.0,1.0,time)
	await tween.finished

func frame(t: float, from_target: Vector3, from_distance: float, to_target: Vector3, to_distance: float) -> void:
	lens.following = Vector3.INF
	lens.target = from_target.lerp(to_target,t)
	lens.distance = lerpf(from_distance,to_distance,t)
	lens.update_pose()

func spawn(id: String, at: Vector2i) -> Dictionary:
	# Re-entering while a nowait leave still walks: fade the old figure out by
	# its own instance, so the new one under the same ID is never touched.
	if actors.has(id):
		retire(actors[id].piece)
	var u := Unit.new()
	u.serial = actors.size()+1
	u.pos = at
	u.hp = 10
	var art := id
	if SceneScript.creature(id):
		u.id = id
		u.flags = Unit.CREATURE
		u.level = 1
	elif id=="advisor":
		# An acting advisor walks like the hero, with its own motion sheet.
		u.id = story.hero().class_id
		art = Style.Pack.advisor_art()
	else:
		var record: Dictionary = story.hero() if id=="hero" else Campaign.masters[id]
		u.id = record.class_id
		art = record.get("art_id",id)
	var piece := Piece.new()
	piece.bare = true
	piece.calm = instant
	land.add_child(piece)
	piece.build(u,art,Style.side(0))
	# Keep the figure, its shadows and its water ring. Rings, tiles and arrows belong to the battle.
	for child: Node in piece.get_children():
		if child is MeshInstance3D and child!=piece.shadow and child!=piece.ripple:
			child.visible = false
	piece.position = Grid.center(board,at)
	var actor := {"id":id,"piece":piece,"cell":at,"facing":4,"t":1.0}
	actors[id] = actor
	piece.face(4,lens.sign_x)
	ground(piece,at)
	return actor

# The same grounding as the battle: water, grass and the cast shadow.
func ground(piece: Piece, cell: Vector2i) -> void:
	piece.settle(board.tile(cell))
	if piece.grounded:
		var shade := Piece.shading(lens,light.period()==2)
		piece.lit(shade.direction,shade.length,shade.strength,shade.soften)

func make_advisor_sprite() -> void:
	advisor_sprite = Sprite3D.new()
	advisor_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	companion = Style.Pack.companion()
	advisor_sprite.pixel_size = companion.pixel_size
	advisor_sprite.scale.y = Piece.upright()
	advisor_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	advisor_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	advisor_sprite.shaded = false
	advisor_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	advisor_sprite.visible = false
	land.add_child(advisor_sprite)
	mood("calm")

func mood(kind: String) -> void:
	advisor_sprite.texture = Style.art(Style.config.advisor+kind,"sprites")

# Hovers at the hero's shoulder on the camera's left, bobbing a little.
func float_advisor_sprite(delta: float) -> void:
	var hero: Dictionary = actors.get("hero",{})
	advisor_sprite.visible = not hero.is_empty() and advisor_sprite.texture!=null and companion.presence=="float"
	if not advisor_sprite.visible:
		advisor_sprite_shown = false
		return
	var piece: Piece = hero.piece
	var side := lens.global_basis.x
	# Without an offset the companion keeps its original place, which scales with its pixel size.
	var place: Vector2 = companion.get("offset",Vector2(advisor_sprite.pixel_size*23.0,piece.idle_height*piece.sprite.pixel_size*Piece.upright()*0.8))
	var bob := 0.0 if instant else 0.09*sin(elapsed*2.6)
	var goal := piece.position-side*place.x+lens.global_basis.z*0.4+Vector3.UP*(place.y+bob)
	advisor_sprite.position = advisor_sprite.position.lerp(goal,1.0-exp(-delta*7.0)) if advisor_sprite_shown else goal
	advisor_sprite.modulate.a = piece.filter.a
	advisor_sprite_shown = true

func present(id: String) -> bool:
	return actors.has(id) or id=="advisor" and advisor_sprite.visible

func cell_of(value: Variant) -> Vector2i:
	if value is String:
		if things.has(value):
			return things[value].middle()
		return actors[value].cell if actors.has(value) else SceneScript.NONE
	return SceneScript.cell(value)

func spot(value: Variant) -> Vector3:
	if value is String and actors.has(value):
		var piece: Piece = actors[value].piece
		return piece.position
	if value is String and things.has(value):
		return things[value].position
	return Grid.center(board,SceneScript.cell(value))

func turn(id: String, toward: Variant) -> void:
	var actor: Dictionary = actors[id]
	var goal := cell_of(toward)
	if goal==SceneScript.NONE or goal==actor.cell:
		return
	actor.facing = Hex.direction(actor.cell,goal)
	var piece: Piece = actor.piece
	piece.face(actor.facing,lens.sign_x)

# --- Objects (#73) -----------------------------------------------------------

func add_thing(entry: Dictionary, toward: int) -> StageObject:
	if things.has(entry.id):
		var old: StageObject = things[entry.id]
		old.queue_free()
	var thing := StageObject.new()
	thing.setup(board,entry,toward)
	thing.turn_to(lens.sign_x)
	land.add_child(thing)
	things[entry.id] = thing
	return thing

func place_thing(beat: Dictionary) -> void:
	var from := SceneScript.cell(beat.at)
	var thing := add_thing(beat,StageObject.facing_to(from,cell_of(beat.face)) if beat.has("face") else StageObject.FACING)
	thing.modulate.a = 0.0
	var tween := clip()
	tween.tween_method(func(a: float) -> void: if is_instance_valid(thing): thing.modulate.a = a,0.0,1.0,0.35)
	await tween.finished

# A straight move of the whole object, for an arrival, a departure or a crash.
func slide_thing(beat: Dictionary) -> void:
	var thing: StageObject = things[str(beat.id)]
	var from := thing.position
	var goal := SceneScript.cell(beat.to)
	thing.at = goal
	var end := thing.spot(board,goal)
	var time := float(beat.get("time",1.0))
	if instant or time<=0.0:
		thing.position = end
		return
	var tween := clip()
	tween.tween_method(func(t: float) -> void: if is_instance_valid(thing): thing.position = from.lerp(end,t),0.0,1.0,time)
	await tween.finished

func remove_thing(id: String) -> void:
	if not things.has(id):
		return
	var thing: StageObject = things[id]
	things.erase(id)
	var tween := clip()
	tween.tween_method(func(a: float) -> void: if is_instance_valid(thing): thing.modulate.a = a,1.0,0.0,0.4)
	await tween.finished
	if is_instance_valid(thing):
		thing.queue_free()

func enter(beat: Dictionary) -> void:
	var actor := spawn(str(beat.who),SceneScript.cell(beat.at))
	if beat.has("face"):
		turn(actor.id,beat.face)
	var piece: Piece = actor.piece
	piece.filter.a = 0.0
	var tween := clip()
	tween.tween_method(func(a: float) -> void: if is_instance_valid(piece): piece.filter.a = a,0.0,1.0,0.35)
	await tween.finished

func walk(beat: Dictionary) -> void:
	var id := str(beat.who)
	var actor: Dictionary = actors[id]
	var piece: Piece = actor.piece
	var step := RUN_TIME if beat.get("run",false) else STEP_TIME
	var previous: Vector2i = actor.cell
	for p: Vector2i in SceneScript.route(board,id,actor.cell,SceneScript.cell(beat.to)):
		var tween := clip()
		tween.tween_method(hop.bind(actor,previous,p),0.0,1.0,step)
		await tween.finished
		# A nowait beat may have dismissed the walker; stop instead of moving a freed piece.
		if not here(id,piece):
			return
		previous = p
		actor.cell = p
	piece.stride = 0.0
	if beat.do=="leave":
		await vanish(id)

func hop(t: float, actor: Dictionary, a: Vector2i, b: Vector2i) -> void:
	var piece: Piece = actor.piece
	if not is_instance_valid(piece):
		return
	actor.facing = Hex.direction(a,b)
	piece.face(actor.facing,lens.sign_x)
	piece.position = Grid.center(board,a).lerp(Grid.center(board,b),t)
	piece.settle(board.tile(a if t<0.5 else b))
	piece.stride_to(t)

func act(beat: Dictionary) -> void:
	var id := str(beat.who)
	var actor: Dictionary = actors[id]
	if beat.has("to"):
		turn(id,beat.to)
	var piece: Piece = actor.piece
	match str(beat.motion):
		"attack":
			piece.recoil = Piece.direction(actor.facing)*0.64
		"cast":
			piece.casting = true
		"hit":
			piece.struck = true
	await play(actor)
	# The figure may have left while the motion played (a nowait beat or a skip).
	if is_instance_valid(piece):
		piece.recoil = Vector3.ZERO
		piece.casting = false
		piece.struck = false

# Runs one motion of the shared sheet: the same frames and timing as a battle action.
func play(actor: Dictionary) -> void:
	var tween := clip()
	tween.tween_method(func(t: float) -> void: actor.t = t,0.0,1.0,MOTION_TIME)
	await tween.finished
	actor.t = 1.0

func summon(beat: Dictionary) -> void:
	var by: Dictionary = actors[str(beat.by)]
	turn(by.id,beat.at)
	var caster: Piece = by.piece
	caster.casting = true
	var actor := spawn(str(beat.who),SceneScript.cell(beat.at))
	actor.facing = by.facing
	var piece: Piece = actor.piece
	piece.face(actor.facing,lens.sign_x)
	piece.summoned = true
	piece.particles()
	play(by)
	await play(actor)
	if is_instance_valid(piece):
		piece.summoned = false
	if is_instance_valid(caster):
		caster.casting = false

func dismiss(id: String) -> void:
	if not actors.has(id):
		return
	sparkle(spot(id))
	await vanish(id)

func vanish(id: String) -> void:
	# Already gone: a nowait dismiss or leave can remove a figure first.
	if not actors.has(id):
		return
	var piece: Piece = actors[id].piece
	actors.erase(id)
	await retire(piece)

# Fades a figure that no longer belongs to any ID, then frees it.
func retire(piece: Piece) -> void:
	if not is_instance_valid(piece) or ghosts.has(piece):
		return
	ghosts.append(piece)
	var tween := clip()
	tween.tween_method(func(a: float) -> void: if is_instance_valid(piece): piece.filter.a = a,1.0,0.0,0.4)
	await tween.finished
	ghosts.erase(piece)
	if is_instance_valid(piece):
		piece.queue_free()

# True while id still stands for the same, unfreed piece.
func here(id: String, piece: Piece) -> bool:
	return actors.has(id) and actors[id].piece==piece and is_instance_valid(piece)

func sparkle(pos: Vector3) -> void:
	var sparks := CPUParticles3D.new()
	sparks.one_shot = true
	sparks.amount = 24
	sparks.lifetime = 0.7
	sparks.explosiveness = 0.9
	sparks.direction = Vector3.UP
	sparks.spread = 40
	sparks.initial_velocity_min = 1.4
	sparks.initial_velocity_max = 3.8
	sparks.gravity = Vector3(0,-3,0)
	var mote := BoxMesh.new()
	mote.size = Vector3(0.06,0.12,0.06)
	mote.material = Terrain.paint(Style.c("accent")*3.0,true)
	sparks.mesh = mote
	land.add_child(sparks)
	sparks.position = pos+Vector3.UP*0.5
	sparks.finished.connect(sparks.queue_free)
	sparks.emitting = true

func tide(level: int) -> void:
	board.tide(level)
	land.sync(board)
	decor_layer.sync(board)
	backdrop.sync(board)
	for actor: Dictionary in actors.values():
		var piece: Piece = actor.piece
		piece.position = Grid.center(board,actor.cell)
		ground(piece,actor.cell)

# Crystals are shader materials (see Terrain.crystal_material): every theme
# shader takes the three colour parameters, so those fade to mist, and a
# shader that also declares "fade" dims its glow with it.
func wither(p: Vector2i) -> void:
	if not land.gems.has(p):
		return
	var mat: Material = land.gems[p].material_override
	var mist := Style.c("mist")
	if mat is StandardMaterial3D:
		var tween := clip().set_parallel()
		tween.tween_property(mat,"albedo_color",mist,WITHER_TIME)
		tween.tween_property(mat,"emission_energy_multiplier",0.0,WITHER_TIME)
		return
	if not mat is ShaderMaterial or not (mat as ShaderMaterial).shader:
		return
	var gem := mat as ShaderMaterial
	var names: Array = []
	for uniform: Dictionary in gem.shader.get_shader_uniform_list():
		names.append(uniform.name)
	# A capture sweep still running would mix in the old colours: settle it.
	land.sweeps.erase(p)
	gem.set_shader_parameter("capture",1.0)
	var steps: Array[Callable] = []
	for key: String in GEM_COLORS:
		for name: String in [key,"old_"+key]:
			var from: Variant = gem.get_shader_parameter(name)
			if names.has(name) and from is Color:
				steps.append(func(tween: Tween) -> void:
					tween.tween_method(func(c: Color) -> void: gem.set_shader_parameter(name,c),from,mist,WITHER_TIME))
	if names.has("fade"):
		var glow: Variant = gem.get_shader_parameter("fade")
		var start := float(glow) if glow is float else 0.0
		steps.append(func(tween: Tween) -> void:
			tween.tween_method(func(f: float) -> void: gem.set_shader_parameter("fade",f),start,1.0,WITHER_TIME))
	if steps.is_empty():
		return
	var tween := clip().set_parallel()
	for step: Callable in steps:
		step.call(tween)

func say(beat: Dictionary) -> void:
	var entry: Dictionary = lines[int(beat.line)]
	# A line whose requires fail is not said; the staging around it still plays.
	if not story.allows(Campaign.B.integers(entry)):
		return
	var words: Dictionary = entry.text
	var speaker := str(entry.speaker)
	line = {"speaker":speaker,"text":story.substitute(str(words.get(lang,words.get("zh",""))))}
	if entry.has("speaker_alias"):
		line.speaker_alias = entry.speaker_alias
	if entry.has("portrait"):
		line.portrait = entry.portrait
	grant(int(beat.line))
	if granted.get(int(beat.line)) is Dictionary:
		line.notice = granted[int(beat.line)].words
	history.append(line)
	scroll = 0
	shown = 0.0
	settled = 0.0
	var options := story.options(Campaign.B.integers(entry),lang)
	if rushing and options.is_empty():
		line = {}
		return
	if not options.is_empty():
		# The run ahead stops here; the choice waits however the scene plays.
		rushing = false
		shown = line.text.length()
	var emote := str(beat.get("emote",""))
	if speaker=="advisor":
		mood("warn" if emote in ["exclaim","sweat","anger"] else "tip")
	else:
		mood("calm")
	spotlight = speaker if present(speaker) else ""
	if present(speaker) and emote!="":
		emotes.append({"who":speaker,"icon":emote,"age":0.0})
	waiting = true
	if options.is_empty():
		await advanced
	else:
		choices = options
		choice_focus = 0
		var picked: int = await chose
		story.choose(phase,choices[picked].sets)
		history.back().picked = choices[picked].text
		var unlocks: Dictionary = choices[picked].unlocks
		choices = []
		# An option's unlocks come at once; with a notice the line stays to show it,
		# joined with the line's own notice, if any.
		var said: Variant = granted.get(int(beat.line))
		var gained := story.option_notice(said.gains if said is Dictionary else {},unlocks,story.unlock(unlocks,stage_index),lang)
		if not gained.is_empty() and not rushing:
			line.notice = gained
			await advanced
	waiting = false
	line = {}

# Picks an option of the line on screen; a choice is never made for the player.
func choose(option: int) -> void:
	if choices.is_empty() or reading or option<0 or option>=choices.size():
		return
	chose.emit(option)

func move_choice(step: int) -> void:
	if not choices.is_empty():
		choice_focus = posmod(choice_focus+step,choices.size())

# --- Input ------------------------------------------------------------------

func next() -> void:
	if done or reading or not choices.is_empty():
		return
	if not line.is_empty() and shown<line.text.length():
		shown = line.text.length()
	elif waiting:
		advanced.emit()

func skip() -> void:
	if not choices.is_empty():
		return
	if not choice_ahead():
		close_scene()
		return
	rushing = true
	if waiting:
		advanced.emit()

# Whether a later line of the script would still ask the player something.
func choice_ahead() -> bool:
	var beats: Array = scene.get("beats",[])
	for i: int in range(beat_at,beats.size()):
		var beat: Dictionary = beats[i]
		if beat.get("do")=="say" and int(beat.line)<lines.size():
			var entry: Dictionary = Campaign.B.integers(lines[int(beat.line)])
			if entry.has("choices") and story.allows(entry) and not (i==beat_at and waiting):
				return true
	return false

# Gives a said line's unlocks once (#86), keeping its notice when it shows one.
func grant(index: int) -> void:
	if granted.has(index) or index<0 or index>=lines.size():
		return
	var entry: Variant = Campaign.B.integers(lines[index])
	granted[index] = true
	if entry is Dictionary and entry.get("unlocks") is Dictionary and story.allows(entry):
		var gains := story.unlock(entry.unlocks,stage_index)
		var words := story.notice(entry.unlocks,gains,lang)
		if not words.is_empty():
			granted[index] = {"words":words,"gains":gains}

func close_scene() -> void:
	if done:
		return
	# Lines a skip passed by still unlock what they would have.
	var beats: Array = scene.get("beats",[])
	for i: int in range(beat_at,beats.size()):
		if beats[i] is Dictionary and beats[i].get("do")=="say":
			grant(int(beats[i].line))
	done = true
	apply_speed()
	finished.emit()

func toggle_log() -> void:
	reading = not reading and not history.is_empty()
	scroll = 0
	hold(reading)

func toggle_auto() -> void:
	auto = not auto

func toggle_fast() -> void:
	fast = not fast
	apply_speed()

func apply_speed() -> void:
	Engine.time_scale = FAST if (fast or held) and not done else 1.0

# Controllers pick options with the d-pad and the accept button.
func _unhandled_input(event: InputEvent) -> void:
	if done or reading or choices.is_empty() or not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_left"):
		move_choice(-1)
	elif event.is_action_pressed("ui_down") or event.is_action_pressed("ui_right"):
		move_choice(1)
	elif event.is_action_pressed("ui_accept"):
		choose(choice_focus)
	else:
		return
	get_viewport().set_input_as_handled()

func _has_point(_point: Vector2) -> bool:
	return true

# The only clickable spots are the controls' buttons.
func hit(point: Vector2) -> Dictionary:
	return controls.hit(point)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var item := hit(event.position)
		if event.pressed:
			pressed = item.get("rect",Rect2())
		else:
			var old := pressed
			pressed = Rect2()
			var action: Callable = item.get("callback",Callable())
			if action.is_valid():
				if old.has_point(event.position):
					action.call()
			else:
				next()
		accept_event()
	elif reading and event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP:
			scroll += 1
		elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:
			scroll -= 1
		accept_event()

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if done or key==null:
		return
	if key.keycode==KEY_CTRL:
		held = key.pressed
		apply_speed()
		return
	if not key.pressed or key.echo:
		return
	if reading:
		match key.keycode:
			KEY_ESCAPE,KEY_TAB:
				toggle_log()
			KEY_UP:
				scroll += 1
			KEY_DOWN:
				scroll -= 1
		get_viewport().set_input_as_handled()
		return
	if not choices.is_empty():
		match key.keycode:
			KEY_UP,KEY_LEFT:
				move_choice(-1)
			KEY_DOWN,KEY_RIGHT:
				move_choice(1)
			KEY_SPACE,KEY_ENTER,KEY_KP_ENTER:
				choose(choice_focus)
			KEY_TAB:
				toggle_log()
			_:
				if key.keycode>=KEY_1 and key.keycode<=KEY_9:
					choose(key.keycode-KEY_1)
		get_viewport().set_input_as_handled()
		return
	match key.keycode:
		KEY_TAB:
			toggle_log()
		KEY_SPACE,KEY_ENTER,KEY_KP_ENTER:
			next()
		KEY_ESCAPE:
			skip()
		KEY_A:
			toggle_auto()
		KEY_F:
			toggle_fast()
		_:
			return
	get_viewport().set_input_as_handled()

# --- Per frame ----------------------------------------------------------------

func _process(delta: float) -> void:
	elapsed += delta
	# The battle's frame clock: still with reduced motion, faster with speed.
	var playback := delta*speed
	var clock := 0.0 if instant else playback
	for actor: Dictionary in actors.values():
		var piece: Piece = actor.piece
		piece.animate(clock,actor.t)
	for piece: Piece in ghosts:
		piece.animate(clock,1.0)
	for actor: Dictionary in actors.values():
		var piece: Piece = actor.piece
		piece.set_lamp(backdrop.lamp_at(piece.global_position))
	float_advisor_sprite(delta)
	sort_pieces()
	if reading:
		queue_redraw()
		return
	for i: int in range(emotes.size()-1,-1,-1):
		emotes[i].age += playback
		if emotes[i].age>EMOTE_TIME:
			emotes.remove_at(i)
	if not line.is_empty():
		var length: int = line.text.length()
		shown = minf(shown+delta*TYPE_RATE,length)
		if shown>=length:
			settled += delta
			var quick := fast or held
			if waiting and choices.is_empty() and (auto or quick) and settled>=(0.35 if quick else 1.2+length*0.035):
				advanced.emit()
	if shaking>0.0:
		shaking = maxf(0.0,shaking-playback)
		var amount := minf(1.0,shaking*4.0)
		lens.h_offset = randf_range(-0.12,0.12)*amount
		lens.v_offset = randf_range(-0.08,0.08)*amount
	else:
		lens.h_offset = 0.0
		lens.v_offset = 0.0
	update_focus(delta)
	update_backdrop()
	queue_redraw()

# The look the scene uses now: a script's mode, else the theme's.
func current_focus() -> String:
	return shot_focus if shot_focus!="" else focus_style

# A "focus" beat: a mode or the names to keep sharp, blended over time.
func set_focus(beat: Dictionary) -> void:
	focus_on.clear()
	for name: Variant in beat.get("on",[]):
		focus_on.append(str(name))
	if beat.has("mode"):
		shot_focus = str(beat.mode)
	var time := float(beat.get("time",0.6))
	if instant or time<=0.0:
		focus_time = 0.0
		focus_set = false
		return
	focus_from = focus_now if focus_set else FOCUS_OPEN
	focus_time = time
	focus_progress = 0.0
	await pause(time)

static func focus_style_of(value: Variant) -> String:
	if value==null:
		return "cast"
	if value is String and value in FOCUS_STYLES:
		return value
	push_warning("theme.json cutscene_focus must be cast, speaker or off, using cast")
	return "cast"

# Feet and heads of the figures that should stay sharp: the names a focus beat
# keeps while any of them is still on stage, else everyone for "cast", the
# speaker for "speaker", and the camera target when neither shows.
func focus_points() -> Array[Vector3]:
	var points := named_points()
	if not points.is_empty():
		return points
	var figures: Array[Piece] = []
	var style := current_focus()
	if style=="cast":
		for actor: Dictionary in actors.values():
			figures.append(actor.piece)
	elif actors.has(spotlight):
		figures.append(actors[spotlight].piece)
	points = figure_points(figures)
	if advisor_sprite.visible and (spotlight=="advisor" or style=="cast"):
		points.append(advisor_sprite.position)
	if points.is_empty():
		points.append(lens.target)
	return points

# The points of a focus beat's names that are still on stage; names that left no longer count.
func named_points() -> Array[Vector3]:
	var figures: Array[Piece] = []
	var points: Array[Vector3] = []
	for name: String in focus_on:
		if actors.has(name):
			figures.append(actors[name].piece)
		elif name=="advisor" and advisor_sprite.visible:
			points.append(advisor_sprite.position)
		elif things.has(name):
			points.append_array(thing_points(things[name]))
	points.append_array(figure_points(figures))
	return points

static func figure_points(figures: Array[Piece]) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for piece: Piece in figures:
		if piece.visible:
			points.append(piece.position)
			points.append(piece.position+Vector3.UP*piece.focus_height())
	return points

# Every cell an object covers, at its feet and its top, while it slides too.
func thing_points(thing: StageObject) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var shift := thing.position-thing.spot(board,thing.at)
	var tall := Vector3.UP*(thing.texture.get_height()*thing.pixel_size*thing.scale.y if thing.texture else 1.0)
	for p: Vector2i in thing.cover(thing.at):
		var foot := Grid.center(board,p)+shift
		points.append(foot)
		points.append(foot+tall)
	return points

func update_focus(delta: float) -> void:
	var off := current_focus()=="off" and named_points().is_empty()
	var blending := focus_time>0.0 and not instant
	# The theme's "off" and a finished blend to "off" leave depth of field off.
	if not depth or off and not blending:
		focus_set = false
		focus_time = 0.0
		lens.focus(lens.target,0)
		return
	var goal := FOCUS_OPEN if off else lens.span(focus_points())
	if blending:
		# A beat's blend runs over its time, then focus follows as usual.
		focus_progress = minf(1.0,focus_progress+delta*speed/focus_time)
		focus_now = focus_from.lerp(goal,smoothstep(0.0,1.0,focus_progress))
		if focus_progress>=1.0:
			focus_time = 0.0
	elif instant or not focus_set:
		focus_now = goal
	else:
		# Ease toward the new focus rather than snap, unless motion is reduced.
		focus_now = focus_now.lerp(goal,1.0-exp(-delta*FOCUS_RATE))
	focus_set = true
	lens.hold(focus_now)

# Keep the vista on the camera and fade props that stand in front of a figure.
func update_backdrop() -> void:
	# A vista still hidden waits for a laid-out view, so try again until it shows.
	# A wider or narrower view keeps the camera but needs the vista refitted.
	if lens.transform!=last_camera or view.size!=last_view or backdrop.vista and not backdrop.vista.visible:
		last_camera = lens.transform
		last_view = view.size
		backdrop.place(lens,lens.sign_x)
	var figures: Array[Rect2] = []
	var depths: Array[float] = []
	for actor: Dictionary in actors.values():
		var piece: Piece = actor.piece
		figures.append(piece.project(lens,piece.cover_rect()))
		depths.append(-(piece.sprite.global_position-lens.global_position).z*lens.sign_x)
	backdrop.occlude(lens,lens.sign_x,figures,depths)

func sort_pieces() -> void:
	var all: Array[Piece] = []
	for actor: Dictionary in actors.values():
		all.append(actor.piece)
	all.append_array(ghosts)
	var flip := float(lens.sign_x)
	all.sort_custom(func(a: Piece, b: Piece) -> bool: return a.sprite.global_position.z*flip<b.sprite.global_position.z*flip)
	for i: int in all.size():
		all[i].body.render_priority = mini(119,4+i)

# --- Drawing ----------------------------------------------------------------

func head(piece: Piece) -> Vector2:
	var sprite := piece.sprite
	return lens.screen(sprite.global_position+Vector3.UP*piece.world_height())

func top_of(id: String) -> Vector2:
	if id=="advisor" and not actors.has(id):
		return lens.screen(advisor_sprite.global_position+Vector3.UP*advisor_sprite.texture.get_height()*0.5*advisor_sprite.pixel_size*Piece.upright())
	return head(actors[id].piece)

func _draw() -> void:
	offset = Vector2.ZERO
	for entry: Dictionary in emotes:
		draw_emote(entry)
	if not line.is_empty() and present(line.speaker) and not emotes.any(func(e: Dictionary) -> bool: return e.who==line.speaker):
		var tip := top_of(line.speaker)+Vector2(0,-12-(0.0 if instant else 3*sin(elapsed*5)))
		draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-7,-10),tip+Vector2(7,-10)]),c("accent"))
		draw_polyline(PackedVector2Array([tip,tip+Vector2(-7,-10),tip+Vector2(7,-10),tip]),c("ink"),1.5,true)
	# The veil hides the field but not the words, so a line can be read over black.
	if veil>0.0:
		draw_rect(Rect2(Vector2.ZERO,size),Color(c("ink"),veil))
	draw_title()
	if not line.is_empty():
		dialogue_box(story,lang,line,int(shown),waiting)
	offset = Vector2.ZERO
	controls.queue_redraw()

func t(key: String) -> String:
	return Style.terms[key][lang]

func draw_title() -> void:
	var age := elapsed-0.4
	if age<0.0 or age>TITLE_TIME:
		return
	var stage: Dictionary = Campaign.stages[stage_index]
	alpha = smoothstep(0.0,0.6,age)*(1.0-smoothstep(TITLE_TIME-0.8,TITLE_TIME,age))
	offset = Vector2(32,24)
	rect(0,0,3,44,c("accent"))
	txt("%02d" % (stage_index+1),16,12,80,15,"mist",false,"display")
	txt(stage.name[lang],16,34,520,26,"accent",false,"display")
	alpha = 1.0
	offset = Vector2.ZERO

func draw_emote(entry: Dictionary) -> void:
	var id: String = entry.who
	if not present(id):
		return
	var age: float = entry.age
	var pop := minf(1.0,age/0.12)
	var fade := 1.0-smoothstep(EMOTE_TIME-0.3,EMOTE_TIME,age)
	var top := top_of(id)
	var ink := Color(c("ink"),fade)
	var icon_name: String = entry.icon
	if icon_name=="sweat":
		var drop := top+Vector2(16,-4-4*minf(1.0,age/0.5))
		draw_colored_polygon(PackedVector2Array([drop+Vector2(0,-9),drop+Vector2(-4.5,0),drop+Vector2(4.5,0)]),Color(c("water"),fade))
		draw_circle(drop,4.5,Color(c("water"),fade))
		draw_circle(drop+Vector2(-1.5,-1),1.4,Color(c("paper"),fade))
		return
	var center := top+Vector2(16,-28-6*pop)
	var r := 15.0*pop
	draw_colored_polygon(PackedVector2Array([center+Vector2(-7,r-4),center+Vector2(1,r-2),center+Vector2(-12,r+9)]),ink)
	draw_circle(center,r+1.5,ink)
	draw_circle(center,r,Color(c("paper"),fade))
	if pop<1.0:
		return
	var font := Style.font("display")
	match icon_name:
		"exclaim","question":
			var glyph := "!" if icon_name=="exclaim" else "?"
			var color := Color(c("red") if icon_name=="exclaim" else c("blue"),fade)
			draw_string(font,center+Vector2(-12,8),glyph,HORIZONTAL_ALIGNMENT_CENTER,24,22,color)
		"dots":
			for i: int in 3:
				draw_circle(center+Vector2(-7+i*7,2),2.2,ink)
		"note":
			draw_circle(center+Vector2(-3,5),3.6,ink)
			draw_line(center+Vector2(0.4,5),center+Vector2(0.4,-8),ink,2)
			draw_line(center+Vector2(0.4,-8),center+Vector2(6,-4),ink,2)
		"anger":
			var red := Color(c("red"),fade)
			for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				var a := center+corner*2.5
				draw_line(a,a+Vector2(corner.x*6,0),red,2.4)
				draw_line(a,a+Vector2(0,corner.y*6),red,2.4)
		"spark":
			var accent := Color(c("accent"),fade)
			for i: int in 8:
				var dir := Vector2.from_angle(i*TAU/8)
				draw_line(center+dir*2.5,center+dir*(9.0 if i%2==0 else 5.5),accent,2)

# Drawn after the scene and the tone, so a filter over the lines never reaches
# the buttons or the log. Input stays with the scene, which asks hit() here.
class Controls extends "../battle/painter.gd":
	var scene: Object

	func _draw() -> void:
		cursor = get_local_mouse_position()
		offset = Vector2.ZERO
		zones.clear()
		elapsed = scene.elapsed
		instant = scene.instant
		pressed = scene.pressed
		var right := size.x-24
		var keys: Dictionary = Style.terms.hotkeys
		button(scene.t("skip"),right-150,18,150,40,scene.skip,false,true,"","",keys.back)
		button(scene.t("fast_forward"),right-262,18,104,40,scene.toggle_fast,scene.fast,true,"","",keys.fast_forward)
		button(scene.t("auto_play"),right-374,18,104,40,scene.toggle_auto,scene.auto,true,"","",keys.auto_play)
		button(scene.t("log"),right-506,18,124,40,scene.toggle_log,scene.reading,not scene.history.is_empty(),"","",keys.log)
		if not scene.choices.is_empty() and not scene.reading:
			draw_choices()
		if scene.reading:
			draw_log()

	# A line's options, stacked above the text box; the highlighted one follows
	# the keys or the controller, and a click picks any of them.
	func draw_choices() -> void:
		var count: int = scene.choices.size()
		var width := minf(640.0,size.x-64)
		var step := minf(56.0,(size.y-BOX-24-160)/count)
		var top := size.y-BOX-24-24-count*step
		for i: int in count:
			button(scene.choices[i].text,(size.x-width)/2,top+i*step,width,step-8,scene.choose.bind(i),i==scene.choice_focus,true,"","",str(i+1) if i<9 else "")

	# Lines heard so far, newest at the bottom. The scene holds still while it is open.
	func draw_log() -> void:
		offset = Vector2.ZERO
		draw_rect(Rect2(Vector2.ZERO,size),Color(c("ink"),0.72))
		var width := minf(980.0,size.x-80)
		var height := size.y-150
		offset = Vector2((size.x-width)/2,84)
		plate(Rect2(0,0,width,height),"drawer")
		txt(scene.t("log"),28,26,width-56,22,"accent",false,"display")
		var row := 92.0
		var rows := maxi(1,int((height-70)/row))
		scene.scroll = clampi(scene.scroll,0,maxi(0,scene.history.size()-rows))
		var last: int = scene.history.size()-scene.scroll
		var first := maxi(0,last-rows)
		var y := 58.0
		for i: int in range(first,last):
			var entry: Dictionary = scene.history[i]
			var id: String = entry.speaker
			var current: bool = i==scene.history.size()-1
			if id!="narrator":
				txt(scene.story.speaker_name(id,scene.lang,entry.get("speaker_alias")),28,y+12,width-56,17,"accent" if current else "brass",false,"display")
			var said: String = entry.text
			if entry.has("picked"):
				said += "  › "+entry.picked
			paragraph(said,28,y+28,width-56,2,18,"mist" if id=="narrator" else "paper")
			if i<last-1:
				rect(28,y+row-8,width-56,1,Color(c("brass"),0.35))
			y += row
		offset = Vector2.ZERO
