extends "hud_status.gd"

# Three roomy summon cards with scrolling read better than four packed ones.
const VISIBLE_ROWS := 3
const ROW_HEIGHT := 124

func target_type(e: Dictionary) -> int:
	if e.mode==5:
		return 4
	if e.mode==4:
		return e.radius
	return 3 if e.radius>0 else 0

func glyphs(e: Dictionary,x: float,y: float) -> void:
	zone(Rect2(x,y,325,20),Callable(),Style.trajectory(e,game.lang)+" · "+w("target",target_type(e)))
	var code: String = ["melee","mid","line","ignore","ignore","ignore"][e.mode]
	if e.mode==1:
		code = ["low","mid","high"][Style.ARC_HEIGHTS.find(e.arc)]
	image(Style.art("glyph_range_"+code),x,y,20)
	txt(Style.trajectory(e,game.lang),x+26,y+10,166,13)
	image(Style.art("glyph_target_"+["single","self","self","area","all"][target_type(e)]),x+198,y,20)
	txt(w("target",target_type(e)),x+223,y+10,102,13)

# The MP shown is what this side pays: third-party units cast for free.
func spell_info(e: Dictionary,side: int = 0) -> String:
	return "%d%s\u2009%s\u2009%s"%[game.state.price(side,e),t("mp"),w("kinds",e.kind),w("target",target_type(e))]

const SPELL_STEP := 76

func spell_height(count: int) -> int:
	return 48+SPELL_STEP*count

func drawer_panel(kind: int) -> void:
	var shift := 18*(1-alpha)
	var right := size.x-360+shift
	if kind==DETAIL:
		panel(right-360,size.y-608,360,520,"drawer")
		detail(game.field.state.units[drawer_unit])
	elif kind==Phase.SPELL:
		var height := spell_height(game.actor.skills.size())
		panel(right-340,size.y-88-height,340,height,"drawer")
		txt(t("cast"),16,21,214,16,"paper",false,"display")
		button(t("back"),264,10,62,23,game.back,false,true,"","",keycap("back"))
		for i: int in game.actor.skills.size():
			var id: String = game.actor.skills[i]
			var y := 40+SPELL_STEP*i
			var ok := not interactive or not game.matches("cast",id).is_empty()
			var row := Rect2(10,y,320,72)
			plate(row,"button" if ok else "inner")
			icon(id,18,y+11,32)
			txt(game.spells[id].name[game.lang],56,y+12,124,13,"paper" if ok else "muted")
			txt(spell_info(B.spells[id],game.actor.side),180,y+12,144,11,"paper" if ok else "muted")
			var description: String = game.spells[id].description[game.lang]
			paragraph(game.spells[id].summary[game.lang],55,y+22,267,2,11,"mist" if ok else "muted")
			zone(row,game.choose.bind("cast",id) if ok else Callable(),(t("picker_spell") if ok else t("unavailable"))+"\n"+Style.trajectory(B.spells[id],game.lang)+"   "+spell_info(B.spells[id],game.actor.side)+"\n"+description,"spell",id,Style.terms.hotkeys.numbers[i])
	else:
		panel(right-540,size.y-624,540,536,"drawer")
		summons()
		if not expanded:
			cycle_panel(right-738,size.y-624)

func detail(u: Unit) -> void:
	var row: Dictionary = B.creatures.get(u.id,{})
	var cycle: int = row.get("cycle",0)
	var movement: int = row.get("movement",B.tuning.master_movement)
	var s := game.state
	unit_icon(u,16,12,48)
	zone(Rect2(16,12,48,48),Callable(),game.unit_name(u))
	txt(game.unit_name(u),72,20,176,14,"paper")
	right_text(w("direction",u.facing),344,20,12,"mist")
	zone(Rect2(248,8,96,24),Callable(),t("direction_label")+w("direction",u.facing))
	txt(game.classes[u.id].name[game.lang] if u.master() else level_text(u),72,40,184,12,"mist")
	if not u.master() and not B.named(u.id):
		rect(264,38,80,5,c("recess"))
		rect(264,38,u.sat*0.8,5,c("gain"))
	hp_bar(72,52,192,u,u.hp)
	right_text("HP %d/10"%u.hp,344,56,12)
	txt(t("next_action")%(u.wait+u.remaining),16,72,224,12,"mist")
	if u.remaining:
		zone(Rect2(248,64,96,16),Callable(),w("status",u.flags&7)+" · "+game.tip("status"))
		icon("status_"+Style.STATUS[u.flags&7],248,64,16)
		txt(t("minutes")%u.remaining,272,72,72,12,"low")
	divider(16,86,328)
	icon(Style.ELEMENTS[u.element()],15,96,24)
	txt(w("elements",u.element()),40,108,69,13)
	zone(Rect2(12,94,96,32),Callable(),game.tip("element"))
	var bonus: int = B.cycle[cycle][s.period()]
	icon(["clock","day","night"][cycle],107,96,24)
	txt(w("cycle",cycle)+" %+d"%bonus,134,108,91,13,"gain" if bonus>0 else ("b" if bonus<0 else "mist"))
	zone(Rect2(105,94,120,32),Callable(),"%s %+d   %s %+d"%[w("periods",1),B.cycle[cycle][1],w("periods",3),B.cycle[cycle][2]])
	icon("move_"+Style.MOVES[movement],230,96,24)
	txt(w("movement",movement),258,108,84,13)
	var costs: PackedStringArray = []
	for tile: int in range(6,10):
		var cost := Movement.cost(tile,row,true)
		costs.append("×" if cost<0 else str(cost))
	zone(Rect2(227,94,110,32),Callable(),t("depth")+" / ".join(costs)+"   "+t("height_diff")+" "+("∞" if movement==4 else str(B.tuning.step_height)))
	if u.master():
		var flow := T.economy(s,u.side)
		txt("%s %d/%d  "%[t("mp"),s.mp[u.side],u.stat("max_mp")]+t("income")+" +%d  "%flow.income+t("crystal")+" %d"%s.board.owners.values().count(u.side),16,139,328,13,"move")
		zone(Rect2(15,125,328,30),Callable(),t("base_income")+" %d"%(2*u.stat("magic"))+" · "+t("net")+" %+d"%(flow.income-flow.upkeep))
	else:
		var order := 0
		for other: Unit in s.units:
			if other.side==u.side and not other.master() and other.serial<=u.serial:
				order += 1
		txt(t("summon")+" %d %s    "%[0 if u.side>=2 else row.summon_mp,t("mp")]+t("hourly_cost")+" %d   "%upkeep_of(u)+t("summon_order")+" %d"%order,16,139,328,14,"move")
		zone(Rect2(15,125,328,30),Callable(),game.tip("order"))
		txt(matchup(u.element()),18,443,324,14,"frost")
	detail_stats(u,18,161)
	divider(16,211,328)
	icon("act_attack",16,220,22)
	zone(Rect2(16,220,22,22),Callable(),t("attack")+" · "+Style.trajectory(u.basic(),game.lang))
	txt(t("attack")+"   ·   "+(game.classes[u.id].weapon[game.lang] if u.master() else game.names[u.id].attack_name[game.lang]),46,231,296,15,"paper")
	glyphs(u.basic(),18,249)
	divider(16,278,328)
	icon("act_cast",16,284,22)
	zone(Rect2(16,284,22,22),Callable(),t("cast"))
	txt(t("cast"),46,295,290,15,"paper")
	if u.skills.is_empty():
		txt(game.tip("none"),20,333,320,14,"mist")
	elif u.master() or u.skills.size()>1:
		for i: int in u.skills.size():
			var id: String = u.skills[i]
			icon(id,16,308+i*26,24)
			zone(Rect2(16,308+i*26,328,24),Callable(),game.spells[id].description[game.lang])
			txt(game.spells[id].name[game.lang],46,320+i*26,126,13)
			txt(spell_info(B.spells[id],u.side),173,320+i*26,173,12,"mist")
	else:
		var e: Dictionary = B.spells[u.skills[0]]
		txt(game.names[u.id].skill_name[game.lang],18,328,170,15)
		txt(spell_info(e,u.side),191,328,155,13,"move")
		glyphs(e,18,347)
		var desc: String = w("effects",e.kind) if e.kind<4 else game.spells[e.id].description[game.lang]
		if e.kind==2:
			desc = desc%w("status",e.mask)
		paragraph(desc,18,381,322,3,14,"mist")
	analysis_button(A.MOVE_ATK,12,461,166,24,u.serial)
	analysis_button(A.MOVE_MAG,182,461,166,24,u.serial)
	analysis_button(A.THREAT,12,487,134,24,u.serial)
	button(t("pin"),150,487,94,24,game.pin,false,true,"pin",t("pin_tip"),keycap("pin"))
	button(t("close"),248,487,100,24,game.back,false,true,"","",keycap("detail"))

func filter_list(tab: int) -> void:
	game.summon_tab = tab
	game.scroll = 0
	preview_id = ""
	refresh_summon_list()
	preview_summon("")

func in_summon_tab(id: String) -> bool:
	return game.summon_tab==0 or B.creatures[id].element==Style.ELEMENTS[game.summon_tab]

func refresh_summon_list() -> void:
	summon_list.clear()
	for id: String in game.actor.species:
		if in_summon_tab(id):
			summon_list.append(id)
	summon_list.sort_custom(earlier)
	game.scroll = clampi(game.scroll,0,maxi(0,summon_list.size()-VISIBLE_ROWS))

func summons() -> void:
	txt(t("summon")+"  ·  "+t("creature"),15,22,280,16,"paper",false,"display")
	button(t("back"),452,11,74,24,game.back,false,true,"","",keycap("back"))
	for i: int in 5:
		var label := t("all") if i==0 else w("elements",i)
		button(label,10+i*104,44,100,24,filter_list.bind(i),game.summon_tab==i,true,Style.ELEMENTS[i] if game.lang=="zh" else "",t("filter")+" · "+label)
	var enemies := {}
	for unit: Unit in game.state.units:
		if unit.alive() and not unit.master() and not game.state.allied(unit.side,game.actor.side):
			enemies[unit.element()] = enemies.get(unit.element(),0)+1
	var show := mini(VISIBLE_ROWS,summon_list.size()-game.scroll)
	for i: int in show:
		var id: String = summon_list[i+game.scroll]
		var row: Dictionary = B.creatures[id]
		var y := 85+i*ROW_HEIGHT
		var reason := game.reason(id) if interactive else ""
		var ok := reason==""
		plate(Rect2(11,y,515,ROW_HEIGHT-2),"button")
		portrait(id,false,17,y+8,44)
		icon(["clock","day","night"][row.cycle],193,y+7,18)
		icon("move_"+Style.MOVES[row.movement],213,y+7,18)
		txt(game.names[id].name[game.lang],69,y+16,124,14,"paper")
		for j: int in 6:
			var value: int = row.move if j==5 else row.levels[0][STAT_KEYS[j]]
			var column := j%3
			var left: int = [69,220,320][column]
			txt(w("stat_names",j)+" "+str(value),left,y+40+j/3*20,[150,98,106][column],12)
		# The reach and skill line keeps to the text column, clear of the portrait.
		txt(Style.trajectory(B.basics[row.basic],game.lang),69,y+82,176,12,"mist")
		if not B.creature_skills(row).is_empty():
			var spell: Dictionary = B.spells[B.creature_skills(row)[0]]
			var skill: String = game.names[id].skill_name[game.lang]+" "+w("kinds",spell.kind)+" %d%s"%[spell.mp,t("mp")]
			txt(skill,252,y+82,264,12,"mist")
		txt("%d %s"%[row.summon_mp,t("mp")],422,y+18,96,15,"move",true)
		txt(t("upkeep")+" %d"%row.upkeep,422,y+44,96,12,"upkeep",true)
		var element := Style.ELEMENTS.find(row.element)
		icon(row.element,17,y+96,18)
		txt(w("elements",element),40,y+105,64,12,"paper")
		txt(matchup(element),106,y+105,240,12,"paper")
		var strong: int = enemies.get(Combat.beats(element),0)
		var weak: int = enemies.get(Combat.beats(element,true),0)
		if strong+weak>0:
			txt(t("on_field"),353,y+105,66,12,"mist")
			if strong:
				txt(BADGES.strong+str(strong),423,y+105,42,12,"move")
			if weak:
				txt(BADGES.weak+str(weak),469,y+105,42,12,"b")
		if not ok:
			rect(11,y,515,ROW_HEIGHT-2,Color(c("recess"),0.58))
			txt(reason,264,y+16,142,12,"b",true)
		zone(Rect2(11,y,515,ROW_HEIGHT-2),game.choose.bind("summon",id) if ok else Callable(),w("elements",element)+" · "+w("cycle",row.cycle)+" · "+w("movement",row.movement)+" · "+t("hourly_cost")+" %d"%row.upkeep+"\n"+(reason if not ok else game.tip("summon")),"summon",id)
	if summon_list.size()>VISIBLE_ROWS:
		var step := float(ROW_HEIGHT*VISIBLE_ROWS)/summon_list.size()
		rect(528,85+game.scroll*step,3,VISIBLE_ROWS*step,c("frost"))
	txt("%d / %d"%[game.scroll+show,summon_list.size()],14,470,510,12,"mist",true)
	if interactive and preview_id!="" and B.creatures.has(preview_id):
		var row: Dictionary = B.creatures[preview_id]
		var i := game.actor.side
		var flow := T.economy(game.state,i)
		var net: int = flow.income-flow.upkeep
		var left: int = game.state.mp[i]-row.summon_mp
		var after: int = net-row.upkeep
		var debt := left+after<0
		txt("%s %d → %d    "%[t("mp"),game.state.mp[i],left]+t("net")+" %+d → %+d"%[net,after],15,493,510,15,"b" if after<0 else "gain",true)
		if debt and game.reason(preview_id)=="":
			warning = game.tip("debt")
			txt(warning,14,514,512,12,"b",true)
	else:
		txt(game.tip("summon"),15,501,510,13,"mist",true)

func earlier(a: String,b: String) -> bool:
	var cost: int = B.creatures[a].summon_mp
	var other: int = B.creatures[b].summon_mp
	return a < b if cost == other else cost < other

func preview_summon(id: String) -> void:
	var f := game.field
	if game.phase==Phase.TARGET:
		f.stops = f.targets
	elif id!="":
		f.stops = game.matches("summon",id)
	else:
		# With no hovered row, combine the legal placements in the current tab.
		f.stops = {}
		for cmd: Dictionary in game.commands[f.destination]:
			if cmd.kind=="summon" and in_summon_tab(cmd.id):
				f.stops[cmd.target] = cmd
	f.invalid.clear()
	for i: int in 6:
		var p := Hex.neighbor(f.destination,i)
		if f.state.board.contains(p) and not f.stops.has(p):
			f.invalid.append(p)
	f.dirty = true
	f.queue_redraw()

func set_preview(tag: String,id: String) -> void:
	if preview_id==id:
		return
	preview_id = id
	var f := game.field
	if game.phase==Phase.SUMMON:
		preview_summon(id)
		return
	if game.phase!=Phase.SPELL:
		return
	f.reach.clear()
	if tag=="spell":
		A.project(f.state,f.active,B.spells[id],f.reach,{},false)
	f.dirty = true
	f.queue_redraw()

