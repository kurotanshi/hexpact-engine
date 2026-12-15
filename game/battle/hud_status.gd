extends "painter.gd"

const Combat = preload("res://core/combat.gd")
const BADGES := {"strong":"▲","weak":"▼","resisted":"◇","neutral":"="}
const TINTS := {"strong":"move","weak":"b","resisted":"spread","neutral":"mist"}
var cycle_pinned := false
const Battle = preload("battle.gd")
const A = preload("analysis.gd")
const Grid = preload("grid.gd")
const Unit = preload("res://core/unit.gd")
const State = preload("res://core/battle_state.gd")
const B = preload("res://core/balance.gd")
const T = preload("res://core/timeline.gd")
const Hex = preload("res://core/hex.gd")
const Movement = preload("res://core/movement.gd")
const Terrain = preload("terrain.gd")
const Phase = Battle.Phase
const ICONS := ["act_move","act_attack","act_cast","analysis_all","analysis_detail","analysis_threat","analysis_move_atk","analysis_move_mag","analysis_all","analysis_threat"]
var game: Battle
var collapsed: bool
var expanded: bool
var map_box: Rect2
var map_scale: float
var map_origin: Vector2
var dragging: bool
var preview_id: String
var map_name: String
var ledger: Dictionary = {}
const DETAIL := 100
var drawer: int = -1
var closing: int = -1
var drawer_unit: int = -1
var completed: int = -1
var drawer_start: float
var order_start: float
var prior_order: Array[int] = []
var warning: String
var last_line: String
var line_start: float
var summon_list: Array[String] = []
var forecast_scroll: int
var terrain_image: Texture2D
var terrain_key: String

func t(key: String) -> String:
	return game.term(key)

func w(key: String,i: int) -> String:
	return game.word(key,i)

func keycap(key: String) -> String:
	return Style.terms.hotkeys[key]

func reset() -> void:
	cycle_pinned = false
	ledger.clear()
	closing = -1
	drawer = -1
	completed = -1
	prior_order.clear()
	terrain_key = ""
	preview_id = ""
	expanded = false
	dragging = false

func hour(side: int, before: int, after: int) -> void:
	ledger[side] = [before,after,elapsed]

func unit_icon(u: Unit,x: float,y: float,d: float,active: bool = false) -> void:
	var record: Dictionary = game.names[u.side if u.master() else u.id]
	portrait(record.get("art_id",record.id),u.master(),x,y,d,active)

func pulse(seconds: float) -> float:
	return 1.0 if instant else 0.72+0.28*sin(elapsed*TAU/seconds)

func meter(i: int) -> void:
	var s := game.state
	var u: Unit = s.units[i]
	var flow := T.economy(s,i)
	var net: int = flow.income-flow.upkeep
	var gems: int = s.board.owners.values().count(i)
	var deficit := s.mp[i]+net<0
	var active := game.actor!=null and game.actor.side==i
	panel(8 if i==0 else size.x-460,8,390,54)
	unit_icon(u,6,5,44,game.actor==u)
	var hint: String = game.tip("flow")%[u.stat("magic"),gems,flow.income,flow.upkeep,flow.living.size()]
	if deficit:
		var alert := game.tip("deficit")%game.unit_name(flow.living[0])
		if active or Rect2(offset,Vector2(390,54)).has_point(cursor):
			warning = alert
		hint += "\n"+alert
		if pulse(1.2)>0.58:
			if Style.icon("warning"):
				icon("warning",35,4,16)
			else:
				txt("!",35,13,13,14,"b")
	hint = t("gauge")+"\n"+hint+"\n"+t("net")+" %+d"%net
	zone(Rect2(0,0,390,54),Callable(),hint)
	zone(Rect2(4,4,46,46),game.focus.bind(i),t("focus")+" "+game.unit_name(u)+("\n"+hint if deficit else ""))
	zone(Rect2(166,4,40,18),Callable(),t("crystal")+" "+str(gems)+"\n"+hint)
	var title := game.unit_name(u)
	if Style.font("body").get_string_size(t("player_number")%(i+1)+"  "+title,HORIZONTAL_ALIGNMENT_LEFT,-1,11).x>110:
		title = title.get_slice(",",0).split("・")[-1]
	txt(t("player_number")%(i+1)+"  "+title,56,13,110,14,"a" if i==0 else "b")
	icon("crystal",168,5,16)
	txt(str(gems),187,13,22)
	txt(t("hourly_net")%net,296,27,88,16,"b" if net<0 else ("gain" if net>0 else "mist"),true)
	var maximum := u.stat("max_mp")
	var scale_max := maxi(maximum,maxi(flow.income,flow.upkeep))
	var current := float(s.mp[i])
	if ledger.has(i) and not instant:
		var row: Array = ledger[i]
		var f := minf(1,(elapsed-row[2])/0.28)
		if f<1:
			current = lerpf(row[0],row[1],f)
			rect(56+f*158,23,2,10,c("frost"))
			txt("%+d"%(row[1]-row[0]),264,33-16*f,52,14,"frost")
	for j: int in 3:
		var y: int = [23,35,43][j]
		var height := 10 if j==0 else 6
		var value: float = [current,flow.income,flow.upkeep][j]
		var color: Color = [Style.side(i,false),c("gain"),c("upkeep") if net>=0 else Color(c("b"),pulse(1.2))][j]
		rect(56,y,158,height,c("recess"))
		rect(56,y,158*value/scale_max,height,color)
	for n: int in range(10,scale_max,10):
		rect(56+158.0*n/scale_max,23,1,26,Color(c("brass"),0.55))
	icon("mp",218,28,16)
	txt("%d/%d"%[s.mp[i],maximum],236,36,58,13,"paper",true,"digits")

func time_str(minutes: int) -> String:
	return "%02d:%02d"%[minutes/60%24,minutes%60]

func period_index(clock: int) -> int:
	if game.state.fixed_period>=0:
		return 4
	var tick := game.state.board.day_cycle_hours*10
	return [3,0,1,1,2,3][clock/tick%6]

func clock_panel() -> void:
	var s := game.state
	var level := s.board.offset
	var p := period_index(s.clock)
	panel(size.x/2-180,8,344,54)
	icon("clock",12,7,22)
	txt(time_str(s.clock),40,18,70,17,"frost",false,"digits")
	if s.board.day_cycle_hours!=24 and p!=4:
		txt("×%d"%(24/s.board.day_cycle_hours),112,17,50,13,"paper")
	icon(["period_twilight","day","period_twilight","night","indoor_light"][p],15,30,17)
	txt(w("periods",p)+" · "+w("light",s.period()),40,38,125,13)
	var hint := "%s %+d   %s %+d"%[w("cycle",1),B.cycle[1][s.period()],w("cycle",2),B.cycle[2][s.period()]]
	if p!=4:
		var step := s.board.day_cycle_hours*10
		var next := s.clock+step-s.clock%step
		while period_index(next)==p:
			next += step
		hint += "   →   "+w("periods",period_index(next))+"  "+t("wait_time")%(next-s.clock)
	zone(Rect2(0,0,172,54),Callable(),hint)
	rect(171,9,1,36,c("bronze"))
	icon("spell_rise" if level>0 else ("spell_ebb" if level<0 else "water"),185,15,24)
	txt(t("water")+" %+d · "%level+w("tides",level+1),218,17,118,13,["upkeep","mist","move"][level+1])
	var remaining := s.board.remaining
	txt(t("time_left")%remaining,218,36,117,12,"mist")
	if remaining>0:
		rect(216,45,114*minf(1,float(remaining)/B.tuning.water_minutes),3,c("move"))
	var stranded := 0
	for u: Unit in s.units:
		if u.alive() and A.stranded(s,u):
			stranded += 1
	zone(Rect2(172,0,172,54),Callable(),t("tide_help")%[remaining,stranded])

func map_size_action() -> String:
	return "shrink" if expanded else "expand"

func minimap() -> void:
	var f := game.field
	if not f.lens:
		return
	var dim := Vector2(340,240) if expanded else Vector2(256,112+column_gap())
	# Keep the enlarged map clear of the quick card and open drawers.
	var right := size.x-8
	if expanded:
		right = size.x-272
		if drawer>=0:
			right -= 586 if drawer==Phase.SUMMON else (368 if drawer==DETAIL else 348)
	var top := 218 if expanded and drawer>=0 else 70
	panel(right-dim.x,top,dim.x,dim.y)
	map_box = Rect2(offset+Vector2(8,8),dim-Vector2(16,48))
	var extent := Vector2(f.lens.extent.x,f.lens.extent.z)
	map_scale = minf(map_box.size.x/(extent.x+3),map_box.size.y/(extent.y+3))
	map_origin = map_box.get_center()-extent*map_scale/2
	draw_rect(map_box,c("recess"))
	var key := str([game.map_index,f.state.board.offset,map_box.size])
	if key!=terrain_key:
		terrain_key = key
		var img := Image.create_empty(int(map_box.size.x),int(map_box.size.y),false,Image.FORMAT_RGBA8)
		for p: Vector2i in f.tiles:
			var point := map_pos(p)-map_box.position
			var color := Color(Terrain.TILES[f.state.board.tile(p)])
			img.fill_rect(Rect2i(Vector2i(point-Vector2(0.87,0.75)*map_scale),Vector2i(ceil(1.74*map_scale),ceil(1.5*map_scale))),color)
		terrain_image = ImageTexture.create_from_image(img)
	draw_texture_rect(terrain_image,map_box,false)
	for p: Vector2i in f.state.board.owners:
		var pt := map_pos(p)
		var color := Style.side(f.state.board.owners[p])
		draw_colored_polygon([pt+Vector2.UP*4,pt+Vector2.RIGHT*3,pt+Vector2.DOWN*4,pt+Vector2.LEFT*3],color)
	for u: Unit in f.state.units:
		if not u.alive():
			continue
		var pt := map_pos(u.pos)
		if u.master():
			draw_circle(pt,5,c("brass"),false,1.5,true)
		draw_circle(pt,3 if u.master() else 2,Style.side(u.side))
		if u==f.active:
			draw_circle(pt,5+pulse(1),c("core"),false,1,true)
	var outline := f.lens.footprint()
	for i: int in outline.size():
		outline[i] = map_origin+outline[i]*map_scale
	var corners := PackedVector2Array([map_box.position,Vector2(map_box.end.x,map_box.position.y),map_box.end,Vector2(map_box.position.x,map_box.end.y)])
	outline.resize(4)
	var clipped := Geometry2D.intersect_polygons(outline,corners)
	for polygon: PackedVector2Array in clipped:
		polygon.append(polygon[0])
		draw_polyline(polygon,c("paper"),1.5,true)
	txt(t("north")+" ↑",16,16,48,12,"paper")
	zone(Rect2(map_box.position-offset,map_box.size),Callable(),t("map_help"),"map")
	var width := (dim.x-8)/4
	var labels := ["rotate","center_actor","fit",map_size_action()]
	var actions := [game.key.bind(KEY_R),game.center_actor,game.key.bind(KEY_F),game.key.bind(KEY_M)]
	for j: int in 4:
		var action_key: String = labels[j]
		var hint := t(["rotate_tip","center_tip","fit_tip",action_key][j])
		var shortcut := keycap(action_key)
		if j==1 and game.phase==Phase.FACE and game.inspected<0 and not game.analysis_menu:
			shortcut = ""
			hint = t(action_key)
		button("",8+j*width,dim.y-32,width-8,24,actions[j],false,true,"",hint,shortcut)
		view_icon(j,offset+Vector2(4+(j+0.5)*width,dim.y-20))

# The map grows modestly. Leave the remaining height between fixed-size panels.
func column_gap() -> int:
	return clampi(int((size.y-720)/24)*8,0,32)

func view_icon(index: int,center: Vector2) -> void:
	var color := c("frost")
	if index==0:
		draw_arc(center,7,-PI/2,PI,24,color,2,true)
		draw_polyline([center+Vector2(-10,3),center+Vector2(-7,-1),center+Vector2(-3,3)],color,2,true)
	elif index==1:
		draw_circle(center,6,color,false,2,true)
		draw_circle(center,2,color)
		for dir: Vector2 in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			draw_line(center+dir*5,center+dir*10,color,2,true)
	elif index==2:
		for dir: Vector2 in [Vector2.ONE,Vector2(-1,1),Vector2(1,-1),-Vector2.ONE]:
			var corner := center+dir*8
			draw_polyline([corner-dir*Vector2(6,0),corner,corner-dir*Vector2(0,6)],color,2,true)
	else:
		draw_circle(center,8,color,false,2,true)
		draw_line(center+Vector2.LEFT*4,center+Vector2.RIGHT*4,color,2)
		if not expanded:
			draw_line(center+Vector2.UP*4,center+Vector2.DOWN*4,color,2)

func map_pos(p: Vector2i) -> Vector2:
	return map_origin+Vector2(Hex.doubled(p).x*Grid.HALF,p.y*1.5)*map_scale

static func portrait_frame_width(u: Unit) -> int:
	return 3 if u.master() else 1

func timeline_portrait(u: Unit, x: float, y: float) -> void:
	unit_icon(u,x,y,30)
	var border := Rect2(offset+Vector2(x,y),Vector2(30,30)).grow(-1)
	draw_rect(border,faded(Style.side(u.side)),false,portrait_frame_width(u))

func timeline() -> void:
	var left := 72 if collapsed else 520
	var width := size.x-left-8
	panel(left,size.y-72,width,64)
	var order := T.upcoming(game.state)
	var ids: Array[int] = []
	for u: Unit in order:
		ids.append(u.serial)
	if prior_order!=ids:
		completed = prior_order[0] if not prior_order.is_empty() else -1
		order_start = elapsed if completed>=0 else -1
		prior_order = ids
	var slide := 0.0 if instant else pow(maxf(0,1-(elapsed-order_start)/0.22),4)
	if slide>0 and completed>=0:
		alpha = slide
		plate(Rect2(7,5,84,54),"button")
		timeline_portrait(game.state.units[completed],33,13)
		alpha = 1.0
	var x := 7.0+86*slide
	var clock := game.state.clock
	var hour_at := clock+60-clock%60
	for i: int in order.size():
		var u: Unit = order[i]
		var wait := u.wait+u.remaining
		while hour_at<=clock+wait and x+42<width:
			rect(x+20,5,1,52,c("brass"))
			rect(x,20,40,22,c("panel"))
			txt(time_str(hour_at),x,31,40,12,"frost",true)
			zone(Rect2(x,4,40,54),Callable(),time_str(hour_at)+" · "+w("periods",period_index(hour_at))+"\n"+t("gauge"))
			if period_index(hour_at)!=period_index(hour_at-1):
				icon("night" if period_index(hour_at)==3 else "day",x+13,4,14)
			if game.actor:
				var flow := T.economy(game.state,game.actor.side)
				if game.state.mp[game.actor.side]+flow.income<flow.upkeep:
					draw_circle(offset+Vector2(x+20,50),4,c("b"))
			x += 42
			hour_at += 60
		var d := 84 if i==0 else 76
		if hour_at<=clock+wait or x+d>width-4:
			break
		var active := u==game.actor and game.phase!=Phase.PLAY
		plate(Rect2(x,5,d,54),"button","gold" if active else "bronze")
		rect(x+5,6,d-10,3,Style.side(u.side))
		if u.master():
			draw_rect(Rect2(offset+Vector2(x-1,3),Vector2(d+2,58)),Style.side(u.side),false,3)
		if active:
			draw_rect(Rect2(offset+Vector2(x+2,7),Vector2(d-4,50)),c("gold"),false,1)
		timeline_portrait(u,x+d/2-15,10)
		if not u.master():
			icon(Style.ELEMENTS[u.element()],x+d-19,25,14)
		if u.remaining>0:
			icon("status_"+Style.STATUS[u.flags&7],x+d-19,10,14)
		rect(x+5,40,(d-10)*u.hp/10.0,3,Style.side(u.side))
		txt(t("active") if active else t("wait_time")%wait,x+2,50,d-4,11,"gold" if active else "mist",true)
		zone(Rect2(x,5,d,54),game.focus.bind(u.serial),t("focus")+" "+game.unit_name(u)+" · "+w("elements",u.element())+" · "+w("status",u.flags&7)+" · HP %d/10 · "%u.hp+t("wait_time")%wait,"unit",u.serial)
		x += d+4

func detail_stats(u: Unit,x: float,y: float) -> void:
	const COLUMNS := 2
	const WIDTH := 162
	for i: int in STAT_KEYS.size():
		var key: String = STAT_KEYS[i]
		var base := u.stat(key)
		var delta := u.stat(key,game.state.period())-base
		var left := x+i%COLUMNS*WIDTH
		var top := y+i/COLUMNS*19
		var label := w("stat_names",i)
		txt(label+" "+str(base),left,top,WIDTH-28 if delta!=0 else WIDTH-3,14)
		if delta!=0:
			txt("(%+d)"%delta,left+WIDTH-27,top,25,11,"gain" if delta>0 else "b")
		zone(Rect2(left,top-7,WIDTH,14),Callable(),"%s  %d %+d = %d"%[label,base,delta,base+delta]+"   "+Style.terms.tips.stats[game.lang][i])

func level_text(u: Unit) -> String:
	return t("level")+" %d   "%u.level+t("experience")+" %d/100"%u.sat

func right_text(value: String,end: float,y: float,px: int,color: String = "paper") -> void:
	var width := Style.font("body").get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	txt(value,end-width,y,width,px,color)

func quick_stats(u: Unit) -> void:
	# Pair long labels in the same column. Movement only needs one digit.
	for cell: int in STAT_KEYS.size():
		var i: int = [0,1,2,3,5,4][cell]
		var left: int = [8,116,196][cell%3]
		var end: int = [108,188,248][cell%3]
		var y := 168+cell/3*24
		var key: String = STAT_KEYS[i]
		var base := u.stat(key)
		var value := u.stat(key,game.state.period())
		var label := w("stat_names",i)
		txt(label,left,y,end-left-(12 if i==5 else 16),12,"mist")
		right_text(str(value),end,y,12,"gain" if value>base else ("b" if value<base else "paper"))
		zone(Rect2(left,y-8,end-left,16),Callable(),"%s  %d %+d = %d   "%[label,base,value-base,value]+Style.terms.tips.stats[game.lang][i])

func hp_bar(x: float,y: float,width: float,u: Unit,after: int) -> void:
	for i: int in 10:
		var color := Style.side(u.side) if i<u.hp else c("recess")
		if i>=mini(u.hp,after) and i<maxi(u.hp,after):
			color = c("gain" if after>u.hp else "attack")
		rect(x+i*width/10,y,width/10-1,8,color)

func quick_cell() -> Vector2i:
	var f := game.field
	if game.phase==Phase.ACTION and game.aim!=Grid.NONE:
		return game.aim
	if f.located>=0:
		return f.state.units[f.located].pos
	if f.hover==Grid.NONE and game.actor:
		return f.state.units[game.subject()].pos
	return f.hover

func quick(y: float) -> void:
	var f := game.field
	var s := f.state
	var p := quick_cell()
	if not s.board.contains(p):
		return
	panel(size.x-264,y,256,208)
	var tile := s.board.tile(p)
	var u := s.at(p)
	var name_text := t("crystal") if s.board.crystal(p) else w("terrain",tile)
	image(Terrain.top(tile),8,8,32)
	image(Style.art("frame_portrait_ring"),8,8,32)
	txt(name_text,48,16,128,14,"paper")
	right_text("(%d, %d)"%[p.x,p.y],248,16,12,"mist")
	var damage := t("damage")%[s.board.elevation(p),B.terrain[tile].damage_pct]
	txt(damage,48,34,200,12)
	var hint := name_text+"   "+damage
	if s.board.crystal(p):
		var owner: int = s.board.owners.get(p,-1)
		var tag := t("tile_healing")+"  "+(t("neutral") if owner<0 else t("player_number")%(owner+1))
		txt(t("tile_healing") if owner<0 else tag,128,16,64,12,"gain")
		hint += "\n"+tag+"   "+game.tip("crystal")
	elif tile==5 or (u and A.stranded(s,u)):
		icon("warning",128,8,16)
		hint += "\n"+(t("poison") if tile==5 else t("stranded"))
	if game.phase==Phase.MOVE and game.commands.has(p):
		hint += "\n"+t("height_diff")+" %+d"%(s.board.elevation(p)-s.board.elevation(game.actor.pos))
	zone(Rect2(8,8,240,40),Callable(),hint)
	rect(8,48,240,1,c("bronze"))
	if not u:
		zone(Rect2(8,56,240,144),Callable(),game.tip("move_cost"))
		txt(t("landing"),8,72,240,16,"move")
		for i: int in Style.MOVES.size():
			var cost := Movement.cost(tile,{"movement":i},true)
			# Pair the two walking and swimming variants vertically.
			var x := 8+(2 if i==4 else i/2)*80
			var row := 92+(i%2)*56
			icon("move_"+Style.MOVES[i],x+12,row,24)
			txt("×" if cost<0 else str(cost),x+40,row+12,28,14,"b" if cost<0 else "paper",true)
			txt(w("movement",i),x+4,row+36,72,12,"mist",true)
		return
	unit_icon(u,8,56,40)
	rect(8,56,2,40,Style.side(u.side))
	var title := game.unit_name(u)
	txt(title,56,64,192,16,"a" if u.side==0 else "b")
	var level: String = game.classes[u.id].name[game.lang] if u.master() else level_text(u)
	txt(level,56,88,192,12,"mist")
	zone(Rect2(8,56,240,40),Callable(),t("player_number")%(u.side+1)+"  "+title+" · "+level+"\n"+Style.trajectory(u.basic(),game.lang))
	var loss: int = f.losses.get(u.serial,0) if game.phase==Phase.ACTION else 0
	hp_bar(8,104,160,u,u.hp-loss)
	right_text("HP %d → %d"%[u.hp,u.hp-loss] if loss>0 else "HP %d/10"%u.hp,248,108,14)
	txt(t("next_action")%(u.wait+u.remaining),8,128,168,14)
	if u.remaining:
		zone(Rect2(176,120,72,16),Callable(),w("status",u.flags&7)+" · "+game.tip("status"))
		icon("status_"+Style.STATUS[u.flags&7],176,120,16)
		right_text(t("minutes")%u.remaining,248,128,12,"low")
	var cycle: int = B.creatures.get(u.id,{}).get("cycle",0)
	var element := u.element()
	if element!=0:
		icon(Style.ELEMENTS[element],8,140,16)
		txt(w("elements",element),32,148,48,12)
		txt(BADGES.strong,80,148,16,12,"move")
		icon(Style.ELEMENTS[Combat.beats(element)],96,140,16)
		txt(BADGES.weak,120,148,16,12,"b")
		icon(Style.ELEMENTS[Combat.beats(element,true)],136,140,16)
	else:
		txt(w("elements",0),8,148,144,12,"mist")
	zone(Rect2(8,136,144,24),Callable(),matchup(element)+"\n"+game.tip("element"))
	icon(["clock","day","night"][cycle],160,140,16)
	zone(Rect2(156,136,24,24),Callable(),w("cycle",cycle)+" %+d"%B.cycle[cycle][s.period()]+"\n"+game.tip("cycle"))
	analysis_button(A.INFO,184,136,64,24,u.serial)
	quick_stats(u)

func analysis_button(i: int,x: float,y: float,width: float,height: float,id: int = -1) -> void:
	var label := w("layers",i)
	var show_icon := width>=100 and Style.font("body").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x<=width-32
	button(label,x,y,width,height,game.analyze.bind(i,id),game.layer.y==i,true,ICONS[i] if show_icon else "",Style.terms.tips.analyses[game.lang][i],Style.terms.hotkeys.layers[i])

func matchup(element: int) -> String:
	if element==0:
		return t("neutral")
	return t("matchup")%[w("elements",Combat.beats(element)),w("elements",Combat.beats(element,true))]

func toggle_cycle() -> void:
	cycle_pinned = not cycle_pinned

func cycle_ring(center: Vector2,radius: float,d: float) -> void:
	var element := 1
	var angle := -PI/2
	var gap := (d/2+1)/radius
	for i: int in B.elements.size():
		var pos := center+Vector2.from_angle(angle)*radius
		icon(Style.ELEMENTS[element],pos.x-d/2,pos.y-d/2,d)
		var end := angle+TAU/B.elements.size()-gap
		draw_arc(offset+center,radius,angle+gap,end,16,faded(c("neutral")),1.5,true)
		var normal := Vector2.from_angle(end)
		var tip := offset+center+normal*radius
		var base := tip-normal.orthogonal()*d*0.25
		draw_colored_polygon([tip,base+normal*d*0.15,base-normal*d*0.15],faded(c("neutral")))
		angle += TAU/B.elements.size()
		element = Combat.beats(element)

func cycle_panel(x: float,y: float) -> void:
	panel(x,y,190,174,"drawer")
	txt(t("cycle_title"),8,17,174,15,"paper",true)
	cycle_ring(Vector2(95,79),34,26)
	zone(Rect2(6,28,178,142),Callable(),game.tip("element"))
	for i: int in BADGES.size():
		var key: String = BADGES.keys()[i]
		var label: String = t(key) if key in ["strong","weak"] else BADGES[key]+" "+t(key)
		txt(label,6+i%2*89,136+i/2*20,88,12,TINTS[key],true)

func emblem() -> void:
	panel(402,8,54,54)
	cycle_ring(Vector2(27,27),16,14)
	zone(Rect2(0,0,54,54),toggle_cycle,t("toggle_cycle")+"\n"+game.tip("element"),"cycle")
	if drawer!=Phase.SUMMON and (cycle_pinned or Rect2(offset,Vector2(54,54)).has_point(cursor)):
		cycle_panel(322,70)

func target_badges() -> void:
	if game.effect.is_empty() or not game.field.lens:
		return
	offset = Vector2.ZERO
	for victim: Unit in game.draft.units:
		if not victim.alive() or not (game.options.has(victim.pos) or victim.pos in game.field.area):
			continue
		var key := Combat.affinity(game.actor.element(),victim.element())
		var label: String = BADGES[key]
		if game.effect.kind==0:
			var damage := Combat.damage(game.draft,game.field.active,victim,game.effect)
			label += " −%d"%mini(victim.hp,damage)
		var pos := game.field.at_screen(victim.pos)/scale
		var width := 46 if game.effect.kind==0 else 24
		var badge := Rect2(pos.x-width/2,pos.y-10,width,19)
		var hint := game.tip("action" if game.phase==Phase.ACTION else "target")
		game.field.target_tips.append({"rect":Rect2(badge.position*scale,badge.size*scale),"hint":game.unit_name(victim)+" · "+t(key)+"\n"+hint})
		plate(badge,"recess",TINTS[key])
		txt(label,pos.x-width/2,pos.y,width,13,TINTS[key],true)
