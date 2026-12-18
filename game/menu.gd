extends "battle/painter.gd"

const Main = preload("main.gd")
const Campaign = preload("campaign.gd")
const B = preload("../core/balance.gd")
const Saves = preload("saves.gd")
const VOLUMES := ["master_volume","music","effects","ui_volume"]
const LABELS := ["master_volume","music","sound","ui_volume"]
const SETTINGS_ORIGIN := Vector2(322,36)
const SETTINGS_STEP := 40
const SETTING_LABELS := ["locale","scale","cpu_speed","fullscreen","instant","click_attack","depth","mute","master_volume","music","sound","ui_volume"]
const SETTING_KEYS := ["lang","compact","speed","fullscreen","instant","click_attack","depth","mute","master_volume","music","effects","ui_volume"]
# The scene detail row appears only for themes with optional scene effects.
const DECOR_ROW := 7
const DECOR_STEP := 37
var jobs := selectable_jobs(Style.Pack.dictionary("protagonist.json"))
var columns_setting := configured_columns(Style.Pack.dictionary("protagonist.json"))
var items: Array[Dictionary] = []
var album_index := 0
var ending_index := 0
var previous_job := ""
var changed_at := 0.0
var previews: Dictionary = {}
var game: Main
var edit: LineEdit
var classes: Dictionary = Style.Pack.records("classes")
var creatures: Dictionary = Style.Pack.records("creatures")

# The room a line's unlock notice takes above its options (#86).
const NOTICE_ROW := 30.0
func t(key: String) -> String:
	return Style.terms[key][game.prefs.lang]

func reset() -> void:
	for control: Node in get_children():
		remove_child(control)
		control.queue_free()
	zones.clear()
	pressed = Rect2()
	if game.page=="stages":
		items = game.story.collection()
		ending_index = 0
	if game.page=="album":
		album_index = items.size()-1
	if game.page=="new":
		previous_job = ""
		edit = LineEdit.new()
		edit.position = Vector2(672,99)
		edit.size = Vector2(292,44)
		edit.max_length = 24
		edit.tooltip_text = t("name")
		edit.text = Campaign.default_name(game.gender,game.prefs.lang)
		edit.add_theme_stylebox_override("normal",Style.box("recess"))
		edit.add_theme_color_override("font_color",c("paper"))
		edit.add_theme_font_size_override("font_size",20)
		add_child(edit)
	if game.page=="settings":
		for i: int in VOLUMES.size():
			var key: String = VOLUMES[i]
			var slider := HSlider.new()
			var row := setting_keys().find(key)
			slider.position = SETTINGS_ORIGIN+Vector2(314,88+row*settings_step()+2)
			slider.size = Vector2(207,32)
			slider.value = game.prefs[key]
			slider.add_theme_stylebox_override("slider",Style.box("recess"))
			slider.add_theme_stylebox_override("grabber_area",Style.box("brass"))
			slider.add_theme_stylebox_override("grabber_area_highlight",Style.box("accent"))
			slider.tooltip_text = t(LABELS[i])
			slider.value_changed.connect(game.volume.bind(key))
			add_child(slider)
	if game.page=="log":
		var log_box := RichTextLabel.new()
		log_box.position = Vector2(244,128)
		log_box.size = Vector2(792,444)
		log_box.add_theme_color_override("default_color",c("paper"))
		log_box.add_theme_font_size_override("normal_font_size",19)
		for line: Dictionary in game.lines.slice(0,game.index+1):
			log_box.text += speaker(line)+"\n"+line.text+"\n"
			if line.has("picked"):
				log_box.text += "› "+line.picked+"\n"
			log_box.text += "\n"
		log_box.scroll_following = true
		add_child(log_box)
		log_box.scroll_to_line.call_deferred(log_box.get_line_count()-1)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		hover_sound(hit(event.position))
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		var item := hit(event.position)
		if event.pressed:
			pressed = item.get("rect",Rect2())
		else:
			var old := pressed
			pressed = Rect2()
			if old.has_point(event.position):
				activate(item)
	queue_redraw()

func _process(delta: float) -> void:
	elapsed += delta
	if visible:
		queue_redraw()

func _draw() -> void:
	cursor = get_local_mouse_position()
	offset = Vector2.ZERO
	zones.clear()
	var margin := position/scale
	var background := Rect2(-margin,size+2*margin)
	draw_rect(background,c("recess"))
	var layers := backdrop()
	if layers.texture:
		draw_texture_rect_region(layers.texture,background,cover(layers.texture.get_size(),background.size))
		if layers.dim>0:
			draw_rect(background,Color(c("recess"),layers.dim))
	var center := Vector2(354,372) if game.page in ["title","new","dialogue"] else size/2
	# Dialogue has no depth buffer. Soften the rings behind the portrait when depth is on.
	var soften := game.page=="dialogue" and bool(game.prefs.get("depth",true))
	var rings := 6+ceili(margin.length()/48)
	for pass_index: int in ((5 if soften else 1) if layers.rings else 0):
		var shift := Vector2.ZERO if pass_index==0 else Vector2.from_angle((pass_index-1)*TAU/4)*2.4
		var gain := 1.0 if not soften else (0.42 if pass_index==0 else 0.16)
		var origin := center+shift
		for i: int in rings:
			var radius := 238+i*24 if i<6 else 358+(i-5)*48
			draw_arc(origin,radius,0,TAU,128,Color(c("brass"),(0.24 if i<6 else 0.08)*gain),1,true)
		for i: int in 12:
			var dir := Vector2.from_angle(i*TAU/12)
			draw_line(origin+dir*238,origin+dir*358,Color(c("bronze"),gain),1,true)
			draw_circle(origin+dir*358,3,Color(c("accent"),gain))
	draw_rect(background.grow(-18),c("bronze"),false,1)
	match game.page:
		"title": title()
		"new": new_game()
		"stages","defeat": stages()
		"dialogue": dialogue()
		"album": album()
		"log":
			panel(202,46,876,628,"drawer")
			txt(t("log"),40,43,796,24,"accent",true)
			button(t("back"),298,545,280,46,game.back,false,true,"","",Style.terms.hotkeys.back)
		"settings": settings()
		"save","continue": slots()
		"pause":
			panel(382,132,516,456,"drawer")
			txt(t("menu"),36,62,444,26,"accent",true)
			for i: int in 4:
				var actions := [game.resume,game.slot_page.bind("save"),game.show_page.bind("settings"),game.title]
				button(t(["resume","save","settings","home"][i]),82,108+i*72,352,52,actions[i],i==0,true,"","",Style.terms.hotkeys.back if i==0 else "")
	if game.notice!="":
		offset = Vector2.ZERO
		txt(t(game.notice),400,684,480,16,"accent",true)

# The page's theme picture, whether the rings show and how strong the dim layer is.
func backdrop() -> Dictionary:
	var own: Variant = null
	if game.page in ["dialogue","log"] and game.story:
		own = Campaign.stages[dialogue_stage()].get("dialogue_background")
	var tex: Texture2D = Style.menu_background(game.page,own)
	return {"texture":tex,"rings":Style.menu_rings(tex!=null),"dim":Style.menu.dim if tex else 0.0}

# The part of a picture that fills an area without stretching: the picture is
# scaled to cover the whole area and the overflow is cut evenly on both sides.
static func cover(picture: Vector2, area: Vector2) -> Rect2:
	var factor := maxf(area.x/picture.x,area.y/picture.y)
	var part := area/factor
	return Rect2((picture-part)/2,part)

# Draw a picture as large as fits inside a box, centred, keeping its shape.
func fit(tex: Texture2D, box: Rect2) -> void:
	var dim := tex.get_size()*minf(box.size.x/tex.get_width(),box.size.y/tex.get_height())
	draw_texture_rect(tex,Rect2(offset+box.position+(box.size-dim)/2,dim),false,Color(Color.WHITE,alpha))

func dialogue_stage() -> int:
	return Campaign.stages.size()-1 if game.phase=="ending" else game.story.selected

func illustration(id: String,x: float,y: float,d: float) -> void:
	var tex := Style.art(id,"portraits")
	if tex:
		draw_texture_rect(tex,Rect2(x,y,d*0.8,d),false)

func title() -> void:
	var hero: Variant = Style.menu.get("title_art")
	if hero is Texture2D:
		fit(hero,Rect2(84,31,526,657))
	elif hero==null:
		illustration(Style.hero_id(game.gender,game.job),84,31,657)
	var subtitle: bool = Style.menu.subtitle
	var logo: Texture2D = Style.menu.get("title_logo")
	if logo:
		fit(logo,Rect2(658,100,528,92 if subtitle else 120))
	else:
		txt(t("title"),658,135,528,58,"accent",true,"display")
	if subtitle:
		var other: String = Style.terms.title[Style.Pack.next_language(game.prefs.lang)]
		txt(other,658,197,528,23,"mist",true,"display")
	for i: int in 4:
		image(Style.title_icon(Style.ELEMENTS[i+1]),805+i*62,230,46)
		zone(Rect2(805+i*62,230,46,46),Callable(),Style.terms.elements[game.prefs.lang][i+1]+" · "+t("cycle_title"))
	var choices := [game.new_game,game.slot_page.bind("continue"),game.fight,game.show_page.bind("settings"),get_tree().quit]
	for i: int in (5 if OS.has_feature("pc") and not OS.has_feature("web") else 4):
		button(t(["new","continue","skirmish","settings","quit"][i]),735,304+64*i,370,51,choices[i],i==0)

func new_game() -> void:
	var lang: String = game.prefs.lang
	var job := game.job
	var row: Dictionary = classes[job]
	illustration(Style.hero_id(game.gender,job),110,42,607)
	panel(564,36,656,648,"drawer")
	txt(t("new"),40,35,400,26,"accent",false,"display")
	txt(t("name"),40,84,64,16)
	for i: int in 2:
		var gender: String = ["male","female"][i]
		button(t(gender),411+i*102,63,96,44,game.choose_gender.bind(gender),game.gender==gender,true,"",t("select_gender")+" · "+t(gender))
	job_grid()
	var basic: Dictionary = B.basics[B.classes[job].type_code]
	radar(job,lang)
	divider(351,359,188,true)
	icon("act_attack",367,360,22)
	zone(Rect2(367,360,22,22),Callable(),t("attack")+" · "+Style.trajectory(basic,lang))
	txt(row.weapon[lang],395,371,218,16,"accent")
	txt(Style.trajectory(basic,lang),369,396,245,15)
	var stats: Dictionary = B.classes[job].adjustments[B.tuning.adjustment]
	txt(Style.terms.stat_names[lang][6]+"   "+str(stats.max_mp),369,422,245,15,"move")
	paragraph(row.description[lang],369,442,245,6,14,"mist")
	button(t("back"),38,565,202,50,game.title,false,true,"",t("home"),Style.terms.hotkeys.back)
	button(t("start_story"),252,565,362,50,game.start,true)

static func selectable_jobs(config: Dictionary) -> Array:
	# Older packs only list available art in variants.
	var legacy := B.classes.keys()
	var ids: Variant = config.get("selectable",legacy)
	if not ids is Array or ids.is_empty():
		push_warning("protagonist.json selectable must be a nonempty array")
		return legacy
	var result: Array[String] = []
	for id: Variant in ids:
		if not id is String or not B.classes.has(id) or id in result:
			push_warning("protagonist.json selectable contains an unknown or duplicate class: %s" % [id])
			return legacy
		result.append(id)
	return result

func default_job() -> String:
	return "class_04" if "class_04" in jobs else jobs[0]

# protagonist.json "columns" (1–4) sets the class grid; otherwise up to six rows.
static func configured_columns(config: Dictionary) -> int:
	var value: Variant = config.get("columns")
	if value==null:
		return 0
	if (value is int or value is float) and value==roundf(value) and value>=1 and value<=4:
		return int(value)
	push_warning("protagonist.json columns must be a whole number from 1 to 4")
	return 0

func job_columns() -> int:
	if columns_setting>0:
		return columns_setting
	return mini(3,ceili(jobs.size()/6.0))

func job_grid() -> void:
	var columns := job_columns()
	var step := 585.0/columns
	# Six rows a page, as many columns as the theme or the class count asks for.
	var per_page := columns*6
	var page := jobs.find(game.job)/per_page
	if jobs.size()>per_page:
		button("‹",449,12,48,38,select_job.bind(jobs[maxi(0,page*per_page-per_page)]),false,page>0)
		txt("%d / %d"%[page+1,ceili(jobs.size()/float(per_page))],499,31,66,16,"accent",true)
		button("›",567,12,48,38,select_job.bind(jobs[mini(jobs.size()-1,page*per_page+per_page)]),false,(page+1)*per_page<jobs.size())
	for i: int in mini(per_page,jobs.size()-per_page*page):
		var id: String = jobs[per_page*page+i]
		var label: String = classes[id].name[game.prefs.lang]
		button(label,38+i%columns*step,119+i/columns*38,step-6,34,select_job.bind(id),id==game.job,true,"",t("choose_class")+" · "+label)

func navigate_jobs(key: Key) -> void:
	var columns := job_columns()
	var i := jobs.find(game.job)
	match key:
		KEY_LEFT when i%columns>0: i -= 1
		KEY_RIGHT when i%columns<columns-1: i += 1
		KEY_UP: i -= columns
		KEY_DOWN: i += columns
		_: return
	if i>=0 and i<jobs.size():
		select_job(jobs[i])

func select_job(id: String) -> void:
	if game.job!=id and id in jobs:
		previous_job = game.job
		game.job = id
		changed_at = elapsed

static func stat_preview(job: String, choices: Array) -> PackedFloat32Array:
	var adjustment: int = B.tuning.adjustment
	var stats: Dictionary = B.classes[job].adjustments[adjustment]
	var result := PackedFloat32Array()
	for key: String in STAT_KEYS:
		var value: int = stats[key]
		var low := value
		var high := value
		for id: String in choices:
			var other: int = B.classes[id].adjustments[adjustment][key]
			low = mini(low,other)
			high = maxi(high,other)
		result.append(inverse_lerp(low,high,value) if high>low else 0.5)
	return result

func radar(job: String,lang: String) -> void:
	const CENTER := Vector2(190,453)
	const RADIUS := 74.0
	for id: String in [job,previous_job]:
		if id!="" and not previews.has(id):
			previews[id] = stat_preview(id,jobs)
	var stats: Dictionary = B.classes[job].adjustments[B.tuning.adjustment]
	var progress := 1.0 if game.prefs.instant else 1.0-pow(maxf(0,1-(elapsed-changed_at)/0.22),3)
	var origin := offset+CENTER
	var prior := PackedVector2Array()
	var shape := PackedVector2Array()
	for ring: int in range(1,5):
		var grid := PackedVector2Array()
		for i: int in 6:
			var axis := Vector2.UP.rotated(i*TAU/6)
			grid.append(origin+axis*RADIUS*ring/4)
			if ring!=4:
				continue
			draw_line(origin,grid[i],c("muted"),1,true)
			# Reserve a small hub so minimum values remain distinct vertices.
			var value: float = previews[job][i]
			if previous_job!="":
				var old: float = previews[previous_job][i]
				prior.append(origin+axis*lerpf(10,RADIUS,old))
				value = lerpf(old,value,progress)
			shape.append(origin+axis*lerpf(10,RADIUS,value))
			var label := "%s %d"%[Style.terms.stat_names[lang][i],stats[STAT_KEYS[i]]]
			if i%3==0:
				txt(label,CENTER.x-90,CENTER.y+axis.y*90,180,15,"paper",true)
			else:
				txt(label,32 if axis.x<0 else 257,CENTER.y+axis.y*RADIUS,91,14,"paper",true)
		grid.append(grid[0])
		draw_polyline(grid,c("brass" if ring==4 else "inner"),1,true)
	draw_colored_polygon(shape,Color(c("move"),0.32))
	if not prior.is_empty():
		prior.append(prior[0])
		draw_polyline(prior,Color(c("accent"),0.58),1.5,true)
	shape.append(shape[0])
	draw_polyline(shape,c("move"),2,true)
	for i: int in 6:
		draw_circle(shape[i],3,c("core"),true,-1,true)

func stages() -> void:
	var lang: String = game.prefs.lang
	var done := game.story.selected==Campaign.stages.size()
	var defeat := game.page=="defeat"
	panel(96,59,1088,602,"drawer")
	txt(t("campaign")+"   /   "+game.story.progress.name,48,53,490,25,"accent",false,"display")
	if not defeat and not items.is_empty():
		button(t("album"),554,32,156,44,game.show_page.bind("album"))
	button(t("save"),720,32,156,44,game.slot_page.bind("save"))
	button(t("home"),886,32,156,44,game.title)
	for i: int in Campaign.stages.size():
		var x := 46+i%10*100
		var y := 102+i/10*51
		if not defeat and game.story.available(i):
			button("%02d"%(i+1),x,y,94,42,game.select_stage.bind(i),i==game.story.selected,true,"",t("choose_stage")+" · "+Campaign.stages[i].name[lang])
		else:
			plate(Rect2(x,y,94,42),"recess")
			txt("%02d"%(i+1),x,y+21,94,17,"accent" if i==game.story.selected else "muted",true,"digits")
	if done:
		txt(t("cleared"),44,300,1000,40,"accent",true,"display")
		var choices := game.story.open_endings()
		if game.story.progress.has("ending"):
			choices = choices.filter(func(row: Dictionary) -> bool: return row.id==game.story.progress.ending)
		if choices.size()>3:
			button("‹",46,489,50,60,turn_ending.bind(-3),false,ending_index>0)
			button("›",990,489,50,60,turn_ending.bind(3),false,ending_index+3<choices.size())
		var count := mini(3,choices.size()-ending_index)
		for i: int in count:
			var choice: Dictionary = choices[i+ending_index]
			button(choice.name[lang],544-count*144+i*288,489,280,60,game.choose_ending.bind(choice),true)
	else:
		var stage: Dictionary = Campaign.stages[game.story.selected]
		var player := game.story.player(stage)
		var opponent: Dictionary = Campaign.masters[stage.opponent_id]
		portrait(player.get("art_id",player.id),true,60,246,124)
		portrait(opponent.id,true,906,246,124)
		zone(Rect2(60,246,124,124),Callable(),player.name[lang])
		zone(Rect2(906,246,124,124),Callable(),opponent.name[lang])
		txt(stage.name[lang],192,256,704,30,"accent",true,"display")
		txt(player.name[lang]+"    ×    "+opponent.name[lang],192,311,704,20,"paper",true)
		txt(stage.victory_condition[lang],192,356,704,17,"mist",true)
		if defeat:
			defeat_buttons()
		else:
			button(t("start"),376,489,336,60,game.dialogue.bind("pre"),true)
		if not defeat and game.story.progress.next_id=="" and not game.story.open_endings().is_empty():
			button(t("cleared"),732,489,240,60,game.stages)
	var labels: PackedStringArray = []
	for id: String in game.unlocked:
		labels.append(creatures[id].name[lang])
	if labels.size()>0 and not defeat:
		txt(t("unlocked")+"   ·   "+"   /   ".join(labels),46,424,996,20,"move",true)

	if not defeat and not game.acquired.is_empty():
		labels.clear()
		for item: Dictionary in game.acquired:
			labels.append(item.name[lang])
		txt(t("album")+"   ·   "+t("unlocked")+"   ·   "+"   /   ".join(labels),46,455,996,20,"move",true)

# The defeat page's offers (#54), the first one highlighted, beside going back.
func defeat_buttons() -> void:
	button(t("back"),200,489,156,60,game.stages,false,true,"","",Style.terms.hotkeys.back)
	var actions := {"continue":game.continue_lost,"retry":game.retry.bind(false),"easier":game.retry.bind(true)}
	var labels := {"continue":"continue_story","retry":"retry","easier":"easier_retry"}
	var offers := Campaign.defeat_offers(game.story.selected)
	if offers.size()==1:
		button(t(labels[offers[0]]),376,489,336,60,actions[offers[0]],true)
		return
	for i: int in offers.size():
		button(t(labels[offers[i]]),376+i*228,489,212,60,actions[offers[i]],i==0)

func turn_ending(step: int) -> void:
	ending_index = clampi(ending_index+step,0,(game.story.open_endings().size()-1)/3*3)

func turn_album(step: int) -> void:
	album_index = clampi(album_index+step,0,items.size()-1)

func album() -> void:
	var item: Dictionary = items[album_index]
	var lang: String = game.prefs.lang
	panel(180,92,920,536,"drawer")
	txt(t("album"),42,54,836,28,"accent",true,"display")
	plate(Rect2(56,112,266,266),"recess")
	image(Style.art(item.image),69,125,240)
	txt(item.name[lang],362,136,496,27,"accent",false,"display")
	txt(creatures[item.creature].name[lang]+"   /   "+item.stage[lang],362,181,496,18,"move")
	paragraph(item.description[lang],362,223,496,6,20)
	button("‹",56,428,66,52,turn_album.bind(-1),false,album_index>0)
	txt("%d / %d"%[album_index+1,items.size()],122,454,134,18,"paper",true)
	button("›",256,428,66,52,turn_album.bind(1),false,album_index+1<items.size())
	button(t("back"),566,428,294,52,game.back,false,true,"","",Style.terms.hotkeys.back)

func speaker(line: Dictionary) -> String:
	return game.story.speaker_name(line.speaker,game.prefs.lang,line.get("speaker_alias"))

func dialogue() -> void:
	var line: Dictionary = game.lines[game.index]
	var id: String = line.speaker
	var art := game.story.face_art(id,line.get("portrait"))
	if id=="advisor":
		image(art,144,75,386)
	elif art:
		draw_texture_rect(art,Rect2(98,24,512,640),false)
	var stage_index := dialogue_stage()
	var stage: Dictionary = Campaign.stages[stage_index]
	txt("%02d   /   "%(stage_index+1)+stage.name[game.prefs.lang],642,131,544,29,"accent",true,"display")
	# A line's notice shows while its options wait too; they move down a row for it.
	if line.has("notice"):
		txt(line.notice,642,176,544,18,"move",true)
	var bottom := position.y/scale.y
	button(t("log"),904,370+bottom,142,44,game.show_page.bind("log"))
	button(t("skip"),1056,370+bottom,140,44,game.advance.bind(true),false,true,"","",Style.terms.hotkeys.back)
	panel(74,433+bottom,1132,229,"drawer")
	plate(Rect2(32,-28,390,54),"panel")
	txt(speaker(line),46,-1,362,21,"accent",true,"display")
	paragraph(line.text,46,46,1036,4,22)
	txt("%02d  /  %02d"%[game.index+1,game.lines.size()],50,183,200,15,"mist")
	var choosing := game.choosing()
	button(t("next")+"   ›",872,160,214,46,game.advance,not choosing,not choosing,"","",Style.terms.hotkeys.next)
	if choosing:
		choice_buttons(line.choices,NOTICE_ROW if line.has("notice") else 0.0)

# A line's options (#81), stacked to the right of the portrait above the text
# box. The highlighted one follows the keys or the controller; a click picks.
func choice_buttons(choices: Array, below: float = 0.0) -> void:
	offset = Vector2.ZERO
	var step := minf(56.0,(188.0-below)/choices.size())
	for i: int in choices.size():
		var focused: bool = i==game.choice_focus
		button(choices[i].text,642,174+below+i*step,554,step-8,game.choose.bind(i),focused,true,"","",str(i+1) if i<9 else "")

func setting_keys() -> Array:
	var keys: Array = SETTING_KEYS.duplicate()
	if Style.Pack.decor_available():
		keys.insert(DECOR_ROW,"decor")
	return keys

func setting_labels() -> Array:
	var labels: Array = SETTING_LABELS.duplicate()
	if Style.Pack.decor_available():
		labels.insert(DECOR_ROW,"decor")
	return labels

func settings_step() -> int:
	return DECOR_STEP if Style.Pack.decor_available() else SETTINGS_STEP

func setting_value(index: int) -> String:
	var key: String = setting_keys()[index]
	var p := game.prefs
	match key:
		"decor": return Style.terms.decor_levels[p.lang][clampi(p.decor,0,2)]
		"lang": return t("language")
		"compact": return t("compact" if p.compact else "standard")
		"speed": return "%d ×"%p.speed
		"master_volume","music","effects","ui_volume": return "%d%%"%p[key]
		_: return t("on" if p[key] else "off")

func settings() -> void:
	panel(SETTINGS_ORIGIN.x,SETTINGS_ORIGIN.y,636,640,"drawer")
	txt(t("settings"),40,40,556,27,"accent",true,"display")
	var labels := setting_labels()
	var keys := setting_keys()
	for i: int in labels.size():
		var label := t(labels[i])
		var row := 88+i*settings_step()
		txt(label,60,row+18,238,16)
		var key: String = keys[i]
		if key in VOLUMES:
			txt(setting_value(i),526,row+18,62,15,"accent")
		else:
			button(setting_value(i),314,row,260,36,game.option.bind(key),false,true,"",t("change")+" · "+label)
	button(t("back"),175,576,286,48,game.back,true,true,"","",Style.terms.hotkeys.back)

func slots() -> void:
	panel(232,78,816,564,"drawer")
	txt(t(game.page),40,55,736,28,"accent",true,"display")
	for i: int in 4:
		var id: String = Saves.SLOTS[i]
		var data: Dictionary = game.slots[id]
		var label := t("autosave") if i==0 else t("slot")+"  %d"%i
		if data.is_empty():
			label += "    ·    "+t(game.slot_status(id))
		elif data.progress.is_empty():
			label += "    ·    "+t("skirmish")
		else:
			label += "    ·    %s    %02d / %02d"%[data.progress.name,data.progress.cleared,Campaign.stages.size()-data.progress.get("skipped_ids",[]).size()]
		if data.has("battle"):
			label += "    ·    "+t("battle")
		var enabled := i!=0 if game.page=="save" else not data.is_empty()
		button(t("overwrite") if game.overwrite==id else label,65,108+i*80,686,62,game.slot.bind(id),game.overwrite==id,enabled,"",t(game.page)+" · "+label)
	button(t("back"),263,453,290,52,game.back,false,true,"","",Style.terms.hotkeys.back)
