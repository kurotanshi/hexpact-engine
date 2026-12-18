extends "hud_drawers.gd"

var tray_missing := false

func _init() -> void:
	primary_style = "move"

func refresh() -> void:
	queue_redraw()
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	if game.phase==Phase.SETUP:
		setup_choices()
	if game.phase==Phase.PLAY:
		dragging = false
		pressed = Rect2()
	if game.inspected>=0 and preview_id!="":
		set_preview("","")
	var next: int = DETAIL if game.inspected>=0 else (int(game.phase) if game.phase in [Phase.SPELL,Phase.SUMMON] else -1)
	if next==DETAIL:
		drawer_unit = game.inspected
	if drawer!=next:
		closing = drawer if next<0 and game.phase not in [Phase.SETUP,Phase.END,Phase.PLAY] else -1
		drawer_start = elapsed
		drawer = next
		preview_id = ""
		if drawer==Phase.SUMMON:
			refresh_summon_list()
	forecast_scroll = 0

func picker(items: Array, index: int, y: float, callback: Callable, hint: String) -> void:
	var option := OptionButton.new()
	option.position = Vector2(size.x-396,y)
	option.size = Vector2(370,40)
	option.focus_mode = FOCUS_NONE
	for item: String in items:
		option.add_item(item)
	option.select(index)
	option.tooltip_text = hint
	option.mouse_entered.connect(sound.emit.bind("ui_hover"))
	option.pressed.connect(sound.emit.bind("ui_open"))
	option.get_popup().popup_hide.connect(sound.emit.bind("ui_close"))
	option.item_selected.connect(callback)
	option.add_theme_font_override("font",Style.font("body"))
	option.add_theme_color_override("font_color",c("paper"))
	for key: String in ["normal","hover","pressed","focus"]:
		var style := Style.box("button" if key=="normal" else "hover")
		style.content_margin_left = 14
		option.add_theme_stylebox_override(key,style)
	option.get_popup().add_theme_stylebox_override("panel",Style.box("drawer"))
	add_child(option)

func setup_choices() -> void:
	var maps: Array = []
	for id: String in Battle.MAPS:
		maps.append(Style.Pack.json_at(Style.Pack.resolve("maps/%s.json"%id))["name_"+game.lang])
	map_name = maps[game.map_index]
	picker(maps,game.map_index,120,game.choose_map,t("select_map"))
	var players: Array = []
	for m: Dictionary in game.masters:
		players.append(m.name[game.lang])
	for i: int in 2:
		picker(players,game.selected[i],246+207*i,game.choose_master.bind(i),t("select_master"))
	if not Battle.Field.SETS.sets.is_empty():
		picker(scenery_names(),game.scenery_choice,584,game.choose_scenery,t("select_scenery"))

func scenery_names() -> Array:
	var names: Array = [t("scenery_from_map")]
	for id: String in Battle.Field.SETS.sets:
		var label: Dictionary = Battle.Field.SETS.sets[id].get("name",{})
		names.append(label.get(game.lang,label.get("en",id)))
	return names

func setup_screen() -> void:
	panel(8,8,400,58)
	txt(t("title"),16,29,240,27,"paper",false,"display")
	button(t("language"),272,12,112,34,game.toggle,false,true,"",t("switch_language"),keycap("language"))
	button(t("back"),410,12,110,34,game.menu_requested.emit,false,true,"",t("home"),keycap("back"))
	panel(size.x-416,8,408,704,"drawer")
	txt(t("skirmish"),20,38,360,24,"paper",false,"display")
	txt(t("battlefield"),20,88,360,16,"mist")
	for i: int in 2:
		var master: Dictionary = game.names[i]
		var y := 174+i*207
		portrait(master.id,true,20,y,54)
		txt(game.with_side(i,game.classes[master.class_id].name[game.lang],"    "),82,y+26,189,17,"a" if i==0 else "b")
		zone(Rect2(20,y,54,54),Callable(),master.name[game.lang])
		button(t("computer") if game.cpu[i] else t("human"),275,y+8,112,38,game.toggle_cpu.bind(i),game.cpu[i],true,"",t("controller"))
		var count := game.state.units[i].species.size()
		txt(t("creature")+"   ·   "+t("all")+"  (%d)"%count,20,y+139,368,16,"mist")
	if not Battle.Field.SETS.sets.is_empty():
		txt(t("scenery"),20,564,360,16,"mist")
	button(t("start"),20,638,368,46,game.begin,true)
	panel(8,size.y-70,848,62)
	txt(map_name+"   %d × %d"%[game.state.board.size.x,game.state.board.size.y],18,31,388,19,"paper")
	txt(t("goal"),414,31,400,15,"mist")

func _process(delta: float) -> void:
	elapsed += delta
	if is_visible_in_tree():
		queue_redraw()

func board_area() -> Rect2:
	return Rect2(8,80,size.x-368,size.y-176)

func _has_point(point: Vector2) -> bool:
	# Cover the gutters so moving between sidebar panels never picks a tile.
	if game and game.phase not in [Phase.SETUP,Phase.END] and game.exchange.is_empty():
		if point.x>=size.x-360 and Rect2(Vector2.ZERO,size).has_point(point):
			return true
	return super(point)

func _draw() -> void:
	# Rebuild hit regions in paint order so drawers and modals intercept the board.
	zones.clear()
	game.field.target_tips.clear()
	cursor = get_local_mouse_position()
	help = ""
	warning = ""
	tray_missing = false
	if not game.exchange.is_empty():
		offset = Vector2.ZERO
		var screen := Rect2(Vector2.ZERO,size)
		draw_rect(screen,Color(c("ink"),0.26))
		zone(screen,game.advance_dialogue)
		button(t("skip"),size.x-174,18,150,40,game.advance_dialogue.bind(true),false,true,"","",keycap("back"))
		var line: Dictionary = game.exchange[game.line_index]
		dialogue_box(game.campaign,game.lang,line,line.text.length(),true)
		return
	if game.phase==Phase.SETUP:
		setup_screen()
		return
	if game.phase==Phase.END:
		dialog()
		return
	if game.phase in [Phase.ACTION,Phase.TARGET]:
		target_badges()
	if game.phase in [Phase.ACTION,Phase.FACE] and game.field.lens and game.inspected<0 and not game.analysis_menu and not game.settings:
		var anchor := game.field.at_screen(game.field.destination)/scale
		var safe := Rect2(game.field.lens.safe.position/scale,game.field.lens.safe.size/scale)
		if Rect2(Vector2.ZERO,size).has_point(anchor):
			if game.phase==Phase.ACTION:
				board_actions(anchor,safe)
			else:
				board_facing(anchor,safe)
	for i: int in 2:
		meter(i)
	clock_panel()
	offset = Vector2(size.x-414,8)
	button(t("switch_lang"),0,0,54,25,game.toggle,false,true,"",t("switch_language"),keycap("language"))
	button(t("options"),0,29,54,25,game.key.bind(KEY_F10),false,true,"",t("settings"),keycap("settings"))
	timeline()
	quick(334+column_gap()+2*meter_growth())
	if game.phase!=Phase.PLAY or collapsed:
		commands(size.y-88)
	minimap()
	capsules()
	if drawer>=0:
		alpha = 1.0 if instant else 1-pow(maxf(0,1-(elapsed-drawer_start)/0.14),3)
		drawer_panel(drawer)
	elif closing>=0 and not instant and elapsed-drawer_start<0.1:
		alpha = 1-(elapsed-drawer_start)/0.1
		interactive = false
		drawer_panel(closing)
		interactive = true
	alpha = 1.0
	emblem()
	advisor()
	if game.settings or game.dismiss_id>=0:
		dialog()

func menu_toggle() -> void:
	game.selected_unit = game.subject()
	game.analysis_menu = not game.analysis_menu
	game.layout()

func board_actions(anchor: Vector2, safe: Rect2) -> void:
	var field := game.field
	var width := 108 if game.lang=="en" else 68
	var count := 4 if game.actor.master() else 3
	var occupied: Array[Rect2] = []
	for piece: Battle.Field.Piece in field.pieces.values():
		var foot := field.lens.screen(piece.position)/scale
		var height := piece.world_height()
		var top := field.lens.screen(piece.position+Vector3.UP*height)/scale
		var margin := maxf(24.0,(foot.y-top.y)*0.55)
		occupied.append(Rect2(foot.x-margin,top.y-6,2*margin,foot.y-top.y+34).abs())
	var tray := action_tray(anchor,safe,width*count+6,occupied)
	if tray.has_area():
		panel(tray.position.x,tray.position.y,tray.size.x,tray.size.y)
		action_buttons(width)
	else:
		tray_missing = true
		var label := t("tray_hint")
		var text_width := Style.font("body").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
		var box := tray_hint_box(safe,text_width)
		if box.has_area():
			offset = box.position
			rect(0,0,box.size.x,box.size.y,Color(c("ink"),0.78))
			txt(label,0,9,box.size.x,12,"paper",true)

static func action_tray(anchor: Vector2, safe: Rect2, width: int, occupied: Array[Rect2]) -> Rect2:
	# Keep the tray clear of character silhouettes and the badges at their feet.
	var left := clampf(anchor.x-width*0.5,safe.position.x,safe.end.x-width)
	for gap: int in range(0,ceili(safe.size.y),48):
		for dy: int in [40+gap,-130-gap]:
			var tray := Rect2(left,anchor.y+dy,width,38)
			if safe.encloses(tray) and not occupied.any(tray.intersects):
				return tray
	return Rect2()

static func tray_hint_box(safe: Rect2, text_width: float) -> Rect2:
	var width := minf(safe.size.x-8.0,text_width+16.0)
	var height := 18.0
	if width<48.0 or safe.size.y<height+8.0:
		return Rect2()
	return Rect2(safe.position.x+(safe.size.x-width)*0.5,safe.end.y-height-4.0,width,height)

func board_facing(center: Vector2, safe: Rect2) -> void:
	var field := game.field
	offset = center.clamp(safe.position+Vector2(68,56),safe.end-Vector2(68,56))
	for i: int in 6:
		var dir := (i+3)%6 if field.lens.sign_x<0 else i
		var pos := Vector2(Hex.STEPS[i])*Vector2(26,38)
		var box := Rect2(pos-Vector2(16,16),Vector2(32,32))
		zone(box,game.commit_action.bind(dir),w("direction",dir),"facing",dir,Style.terms.hotkeys.direction[i])
		var selected := field.active.facing==dir
		plate(box,primary_style if selected else "button")
		var arrow := pos.normalized()
		var side := arrow.orthogonal()*7
		var tip := offset+pos+arrow*8
		var base := offset+pos-arrow*5
		draw_colored_polygon([tip,base+side,offset+pos-arrow*2,base-side],c("ink" if selected else "paper"))

func action_buttons(board_width: int = 0) -> void:
	var master := game.actor.master()
	for i: int in 4:
		var kind: String = ["attack","cast","summon","wait"][i]
		if i==2 and not master:
			continue
		var enabled := i==3 or game.can_use(kind)
		var hint := t(["choose_target","cast_tip","summon_tip","wait_tip"][i])
		if i==1 and not master:
			hint = game.tip("target")
		if not enabled:
			hint = t("unavailable")
			if i==2 and master and not game.actor.species.is_empty():
				hint = game.reason(game.actor.species[0])
				for species_id: String in game.actor.species:
					if game.reason(species_id)==t("blocked"):
						hint = t("blocked")
						break
		var index := i-1 if i==3 and not master else i
		var box := Rect2(264+124*(index%2),8+36*(index/2),116,28)
		if board_width>0:
			box = Rect2(4+index*board_width,4,board_width-2,30)
		button(t(kind),box.position.x,box.position.y,box.size.x,box.size.y,game.action.bind(i+1),false,enabled,"act_"+kind,t(kind)+"\n"+hint,Style.terms.hotkeys.numbers[i])

func command_width() -> int:
	if game.analysis_menu:
		return 336
	if game.phase in [Phase.ACTION,Phase.TARGET,Phase.FACE]:
		return 588 if game.phase==Phase.FACE else 512
	return 256

func commands(y: float) -> void:
	var step := game.phase
	var height := 232 if game.analysis_menu else 80
	panel(8,y+80-height,command_width(),height)
	if game.phase==Phase.PLAY:
		paragraph(game.message,16,12,224,3,14,"paper")
		return
	var u := game.actor
	var id := game.subject() if game.analysis_menu else u.serial
	var target: Unit = game.field.state.units[id]
	var title := game.unit_name(target)
	var title_width := 152.0 if game.analysis_menu else 108.0
	txt(title.get_slice(",",0),8,20,title_width,14,Style.side_key(target.side))
	zone(Rect2(8,8,title_width,24),Callable(),game.with_side(target.side,title))
	if not game.analysis_menu:
		var threat_on := game.layer.y==A.THREAT
		button("",124,8,36,24,toggle_threat,threat_on,true,"analysis_threat",w("layers",A.THREAT)+"\n"+game.tip_line("analyses",A.THREAT),Style.terms.hotkeys.layers[A.THREAT])
	button(t("back" if game.analysis_menu else "analysis"),168,8,80,24,menu_toggle,false,true,"","",keycap("back") if game.analysis_menu else "")
	if game.analysis_menu:
		for i: int in 10:
			analysis_button(i,8+i%2*164,40+i/2*32,156,24,id)
		pin_button(8,200)
		button(t("clear"),172,200,156,24,game.clear_analysis,false,true,"",t("clear_tip"),keycap("clear"))
		return
	if step==Phase.MOVE:
		button(t("stay"),8,44,116 if u.master() else 240,26,game.key.bind(KEY_S),true,true,"act_move",t("move_tip"),keycap("stay"))
	elif step==Phase.ACTION:
		action_buttons()
	elif step==Phase.FACE:
		var nearest: Unit
		for enemy: Unit in game.draft.units:
			if enemy.alive() and not game.draft.allied(enemy.side,u.side) and (not nearest or Hex.distance(enemy.pos,game.field.destination)<Hex.distance(nearest.pos,game.field.destination)):
				nearest = enemy
		var danger := Hex.direction(game.field.destination,nearest.pos) if nearest else -1
		for i: int in 6:
			var dir := (i+3)%6 if game.field.lens and game.field.lens.sign_x<0 else i
			var pos := Vector2(264+106*(i%3),8+34*(i/3))
			var marker := "!" if (dir+3)%6==danger else ("+" if dir==danger else "")
			button(w("direction",dir)+marker,pos.x,pos.y,100,28,game.commit_action.bind(dir),dir==game.field.active.facing,true,"",game.tip("front"),Style.terms.hotkeys.direction[i])
		button(t("auto"),8,44,152,24,game.commit_action.bind(-1),true,true,"",t("auto_tip"),keycap("auto"))
		button(t("back"),168,44,80,24,game.back,false,true,"","",keycap("back"))
		return
	elif step==Phase.TARGET:
		forecast_panel()
	var split := step==Phase.ACTION and u.master()
	if u.master() and step in [Phase.MOVE,Phase.ACTION]:
		button(t("dismiss"),8 if split else 132,height-36,116,24,game.key.bind(KEY_X),false,not T.economy(game.state,u.side).living.is_empty(),"act_dismiss",game.tip("dismiss"),keycap("dismiss"))
	if step!=Phase.MOVE:
		button(t("back"),132 if split else 8,height-36,116 if split else 240,24,game.back,false,true,"","",keycap("back"))

func pin_button(x: float,y: float) -> void:
	button(t("pin"),x,y,156,24,game.pin,false,true,"pin",t("pin_tip"),keycap("pin"))

func modifiers(hit_data: Dictionary,include_neutral: bool) -> PackedStringArray:
	var labels: PackedStringArray = []
	if include_neutral or hit_data.affinity!="neutral":
		labels.append(t(hit_data.affinity).strip_edges())
	if hit_data.has("angle") and (include_neutral or hit_data.bonus!=0):
		labels.append(w("attack_angles",hit_data.angle)+" %+d"%hit_data.bonus)
	if hit_data.has("terrain") and (include_neutral or hit_data.terrain!=100):
		labels.append(t("terrain_rate")%hit_data.terrain)
	return labels

func forecast_panel() -> void:
	var cmd: Dictionary = game.options.values()[0]
	var e := game.effect
	# Third-party units cast for free, so the cost comes from the rules' price.
	var cost: int = game.state.price(game.actor.side,e) if not e.is_empty() else B.creatures[cmd.id].summon_mp
	var meta := game.title_for(cmd)+"  ·  %d %s  ·  "%[cost,t("mp")]+target_range(e)
	txt(game.title_for(cmd)+"  ·  %d %s"%[cost,t("mp")],264,15,240,14,"frost")
	if game.forecast.is_empty():
		paragraph(target_range(e),264,30,238,2,14)
		zone(Rect2(260,4,248,72),Callable(),meta)
		return
	forecast_scroll = clampi(forecast_scroll,0,game.forecast.size()-1)
	var result: Dictionary = game.forecast[forecast_scroll]
	var victim: Unit = game.draft.units[result.unit]
	var hint := meta+"\n"+game.unit_name(victim)+" · "+" · ".join(modifiers(result,true))
	var name_text := game.unit_name(victim)
	if game.forecast.size()>1:
		name_text = "↕ %d/%d "%[forecast_scroll+1,game.forecast.size()]+name_text
		hint += "\n"+t("targets_scroll")
	var hp := "HP %d → %d"%[victim.hp,result.hp] if result.type=="hp" else ""
	var available := 238.0
	if not hp.is_empty():
		available -= Style.font("body").get_string_size(hp,HORIZONTAL_ALIGNMENT_LEFT,-1,minimum_text_size).x+8
	txt(name_text,264,39,available,14)
	if result.type=="hp":
		right_text(hp,502,39,14,"attack" if result.delta<0 else "gain")
		if result.hp==0:
			hint += "\n"+t("defeated")
		txt(" · ".join(modifiers(result,false)),264,62,240,13,TINTS[result.affinity])
	else:
		txt(w("status",result.mask)+"  "+t("minutes")%result.remaining,264,62,240,14,"low")
	zone(Rect2(260,4,248,72),Callable(),hint+"\n"+(t("forecast_help") if e.get("kind")==0 else game.tip("target")),"forecast")

func target_range(e: Dictionary) -> String:
	if e.is_empty():
		return t("adjacent")
	var label := Style.trajectory(e,game.lang)
	if e.radius>0:
		label += " · "+t("radius")%e.radius
	return label

func unpin(key: Vector2i) -> void:
	game.pins.erase(key)
	if game.layer==key:
		game.layer = Grid.NONE
	game.update_layers()

func capsules() -> void:
	var y := 80
	# Win and lose conditions come first (#55), at most four.
	for line: Dictionary in game.objective_lines().slice(0,4):
		panel(8,y,396,28)
		zone(Rect2(6,2,384,24),Callable(),line.text)
		txt(line.text,14,14,376,13,"accent" if line.key=="win" else "attack")
		y += 32
	for key: Vector2i in game.visible_layers():
		panel(8,y,396,32)
		icon("pin" if game.pins.has(key) else ICONS[key.y],8,6,20)
		var label := w("layers",key.y)
		if key.y!=A.FOES:
			label += " · "+game.unit_name(game.field.state.units[key.x])
		zone(Rect2(6,4,262,24),Callable(),label+"\n"+game.tip_line("analyses",key.y))
		txt(label,31,16,236,13,["move","attack","magic","spread","neutral","b","attack","magic","neutral","b"][key.y])
		button(t("remove"),270,5,60,22,unpin.bind(key),false,true,"",t("remove_layer"))
		button(t("clear"),333,5,56,22,game.clear_analysis,false,true,"",t("clear_tip"),keycap("clear"))
		y += 36

func advisor_content() -> PackedStringArray:
	var s := game.field.state
	var cell := quick_cell()
	if game.phase==Phase.MOVE and game.field.located<0 and game.field.hover==Grid.NONE:
		cell = Grid.NONE
	var u := s.at(cell)
	var title := game.panel_name()
	var text := ""
	if game.phase!=Phase.PLAY:
		text = game.tip(Phase.keys()[game.phase].to_lower())
		if game.phase==Phase.FACE:
			title = game.title_for(game.pending)
			var p: Variant = game.pending.get("target")
			if p!=null:
				var victim := game.draft.at(p)
				title += " → "+(game.unit_name(victim) if victim else str(p))
			text = t("lock")+" · "+text
		if game.phase==Phase.ACTION and game.click_attack:
			text = game.tip("action_click")
		if game.phase==Phase.MOVE and s.board.contains(cell):
			if u:
				title = game.unit_name(u)
				var record: Dictionary = game.classes[u.id] if u.master() else game.names[u.id]
				var description: String = record.description[game.lang]
				if description!=u.id and not description.is_empty():
					text = description
				elif not u.master():
					text = record.attack_name[game.lang]+"  ·  "+Style.trajectory(u.basic(),game.lang)+"   "+matchup(u.element())
			else:
				title = t("crystal") if s.board.crystal(cell) else w("terrain",s.board.tile(cell))
				text = t("height_diff")+" %+d   ·   "%(s.board.elevation(cell)-s.board.elevation(game.actor.pos))+game.tip("move")
		if game.tutorial!="" and game.phase==Phase.MOVE:
			text = game.tip(game.tutorial)
		if game.actor and game.actor.side<2 and s.units[game.actor.side].hp<=3:
			warning = game.tip("critical")
		if s.board.contains(cell):
			if s.board.crystal(cell) and not u:
				text = game.tip("crystal")
			elif s.board.tile(cell)==5:
				warning = t("hazard")
			if not u and not game.objective_at(cell).is_empty():
				text = game.objective_at(cell)
			if game.phase==Phase.MOVE and game.field.zoc_stops.has(cell):
				text = game.tip("zoc")
		if game.favorable:
			text = game.tip("element")
		if game.layer.y in [A.MAGIC,A.MOVE_MAG,A.AREA] and s.units[game.layer.x].skills.is_empty():
			text = game.tip("none")
		if (u and A.stranded(s,u)) or (game.field.active and A.stranded(s,game.field.active)):
			warning = game.tip("stranded")
		if not game.field.friendly.is_empty():
			warning = game.tip("friendly")
		if game.phase==Phase.ACTION and game.aim!=Grid.NONE and warning=="":
			text = game.tip("confirm_strike")
	else:
		text = game.message
	if help!="":
		text = help
	if warning!="":
		text = warning
	return [title,text]

func advisor() -> void:
	var who: Variant = game.panel_speaker()
	if who==null:
		return
	var content := advisor_content()
	var title := content[0]
	var text := content[1]
	if last_line!=text:
		last_line = text
		line_start = elapsed
	var age := 1.0 if instant else elapsed-line_start
	var mood := "warn" if warning!="" else ("tip" if help!="" or game.phase!=Phase.MOVE or game.tutorial!="" else "calm")
	var shake := 2*sin(age*TAU/0.08) if age<0.16 and mood=="warn" else 0.0
	var portrait_tex := Style.art(Style.config.advisor+mood) if who=="advisor" else game.campaign.panel_art(who,mood)
	var start := 8 if game.phase==Phase.PLAY and not collapsed else command_width()+16
	if collapsed:
		panel(start,size.y-64+shake,56,56)
		if portrait_tex==Style.blank_portrait(true):
			txt("?",0,28,56,24,"frost",true)
		else:
			image(portrait_tex,0,0,56)
		image(Style.art("frame_portrait_ring"),0,0,56)
		if mood=="warn":
			draw_circle(offset+Vector2(48,8),5,c("b"))
		zone(Rect2(0,0,56,56),game.key.bind(KEY_H),t("show_help")+"\n"+text,"",null,keycap("help"))
	else:
		var width := size.x-start-368
		panel(start,size.y-88,width,80)
		var left := 14
		if portrait_tex!=Style.blank_portrait(true):
			left = 88
			image(portrait_tex,4+shake,4,72)
			zone(Rect2(4,4,72,72),Callable(),game.panel_name())
		zone(Rect2(left,6,width-left-108,24),Callable(),title)
		txt(title,left,18,width-left-108,16,"low" if mood=="warn" else "frost",false,"display")
		alpha = minf(1,age/0.09)
		paragraph(text,left,32,width-left-14,2,15,"paper")
		alpha = 1.0
		button(t("hide_help"),width-98,6,88,24,game.key.bind(KEY_H),false,true,"","",keycap("help"))

# A real on/off switch: when a threat layer is shown, turn it off instead of
# switching to whichever unit the pointer last rested on.
func toggle_threat() -> void:
	game.analyze(A.THREAT,game.layer.x if game.layer.y==A.THREAT else game.subject())

func setting(which: int) -> void:
	match which:
		0: game.compact = not game.compact
		1:
			instant = not instant
			game.field.instant = instant
		2: game.click_attack = not game.click_attack
		3: game.depth_of_field = not game.depth_of_field
		4: game.field.decor = (game.field.decor+2)%3
	game.display_changed.emit()
	game.layout()

func dialog() -> void:
	offset = Vector2.ZERO
	zones.clear()
	rect(0,0,size.x,size.y,Color(c("ink"),0.65))
	zone(Rect2(Vector2.ZERO,size))
	if game.dismiss_id>=0:
		panel(size.x/2-180,size.y/2-84,360,168,"drawer")
		var u: Unit = game.state.units[game.dismiss_id]
		var upkeep: int = T.economy(game.state,u.side).upkeep
		txt(t("dismiss")+"  "+game.unit_name(u)+"  "+t("level")+" %d ?"%u.level,15,31,330,17,"paper",true)
		txt(t("hourly_cost")+"  %d  →  %d"%[upkeep,upkeep-u.upkeep()],16,62,328,16,"paper",true)
		txt(t("refund"),15,89,330,13,"b",true)
		button(t("dismiss"),18,111,167,39,game.confirm_dismiss,false,true,"","",keycap("confirm"),true)
		button(t("back"),193,111,149,39,game.back,false,true,"","",keycap("back"))
		return
	if game.phase==Phase.END:
		panel(size.x/2-220,size.y/2-130,440,260,"drawer")
		txt(game.winner_text(),15,56,410,28,game.winner_key(),true,"display")
		# Which win or lose condition ended the battle (#55).
		var ending: Dictionary = game.objective_end
		if not ending.is_empty() and ending.index<game.state.board.objectives.get(ending.objective,[]).size():
			txt(game.objective_line(ending.objective,game.state.board.objectives[ending.objective][ending.index]),15,90,410,14,"mist",true)
		button(t("rematch"),34,112,372,44,game.restart,true)
		button(t("setup"),34,171,372,44,game.setup)
	else:
		panel(size.x/2-220,size.y/2-168,440,336,"drawer")
		txt(t("settings"),18,32,404,20,"paper",true,"display")
		button(t("menu"),34,64,372,38,game.menu_requested.emit,true)
		button(t("compact"),34,112,180,38,setting.bind(0),game.compact,true,"",t("change")+" · "+t("scale"))
		button(t("instant"),220,112,186,38,setting.bind(1),instant,true,"",t("change")+" · "+t("instant"))
		button(t("click_attack"),34,158,180,38,setting.bind(2),game.click_attack,true,"",t("change")+" · "+t("click_attack"))
		button(t("depth"),220,158,186,38,setting.bind(3),game.depth_of_field,true,"",t("change")+" · "+t("depth"))
		var back_y := 214
		if Style.Pack.decor_available():
			var level: String = Style.terms.decor_levels[game.lang][game.field.decor]
			button(t("decor")+"  ·  "+level,34,204,372,38,setting.bind(4),false,true,"",t("change")+" · "+t("decor"))
			back_y = 254
		button(t("back"),34,back_y,372,38,game.back,false,true,"","",keycap("back"))

func _ready() -> void:
	mouse_exited.connect(leave)

func leave() -> void:
	if not game:
		return
	set_preview("","")
	locate(-1)
	hot = Rect2()

func locate(id: int) -> void:
	if id!=game.field.located:
		game.field.located = id
		game.field.refresh_marks()
		game.update_hold()

func _gui_input(event: InputEvent) -> void:
	if not game.exchange.is_empty():
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
			var item := hit(event.position)
			if event.pressed:
				pressed = item.get("rect",Rect2())
			else:
				var old := pressed
				pressed = Rect2()
				if old.has_point(event.position) and old==item.get("rect"):
					item.callback.call()
		return
	if game.phase==Phase.PLAY and event is InputEventMouseButton and event.pressed and Rect2(size.x-414,37,54,25).has_point(event.position):
		game.key(KEY_F10)
	if game.phase==Phase.PLAY and event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and hit(event.position).get("tag","")=="cycle":
		toggle_cycle()
	if game.phase==Phase.PLAY or not event is InputEventMouse:
		return
	var item := hit(event.position)
	var tag: String = item.get("tag","")
	if event is InputEventMouseMotion:
		hover_sound(item)
		locate(item.value if tag=="unit" else -1)
		if tag=="facing" and game.phase==Phase.FACE:
			game.preview_face(item.value)
		set_preview(tag,item.value if tag in ["summon","spell"] else "")
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if tag=="map" or (not item.is_empty() and item.callback.is_valid()) else CURSOR_ARROW
		if dragging:
			move_map(event.position)
	elif event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragging = tag=="map"
				if dragging:
					move_map(event.position)
				pressed = item.get("rect",Rect2())
			else:
				dragging = false
				var old := pressed
				pressed = Rect2()
				if not item.is_empty() and old.has_point(event.position):
					activate(item)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
			var step := 1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1
			if tag=="map":
				game.field.stop_camera()
				game.field.lens.zoom(game.field.lens.safe.get_center(),step<0)
			elif tag=="summon":
				game.scroll = clampi(game.scroll+step,0,maxi(0,summon_list.size()-VISIBLE_ROWS))
				set_preview(tag,summon_list[game.scroll+int((event.position.y-size.y+539)/ROW_HEIGHT)])
			elif tag=="forecast":
				forecast_scroll += step
	queue_redraw()

func move_map(point: Vector2) -> void:
	game.field.stop_camera()
	var world := (point-map_origin)/map_scale
	var row := clampi(roundi(world.y/1.5),0,game.state.board.size.y-1)
	var col := clampi(roundi((world.x/Grid.HALF-(row&1))/2),0,game.state.board.size.x-1)
	game.field.lens.jump(world)
	game.field.lens.target.y = Grid.center(game.state.board,Vector2i(col,row)).y
	game.field.lens.update_pose()
