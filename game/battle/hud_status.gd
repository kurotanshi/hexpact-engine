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
	var record: Dictionary = game.record(u)
	# A named unit shows the avatar of the character it stands for.
	var avatar := u.master() or not game.character(u).is_empty()
	portrait(record.get("art_id",record.id),avatar,x,y,d,active)

func pulse(seconds: float) -> float:
	return 1.0 if instant else 0.72+0.28*sin(elapsed*TAU/seconds)

const METER_GAUGES := ["mp","income","upkeep"]
const METER_GROWTH := 8

# The MP, income and upkeep bars in a status panel from y 23, each followed
# by its gap (2 px unless the theme sets one), then hud.meter_padding above
# the bottom. Taller rows grow the panel by up to METER_GROWTH px and are
# squeezed to fit beyond that.
func meter_rows() -> Array[Rect2]:
	var heights: Array[float] = []
	var gaps := 0.0
	for j: int in 3:
		heights.append(Style.gauge_height(METER_GAUGES[j]))
		if j<2:
			gaps += Style.gauge(METER_GAUGES[j]).get("gap",2.0)
	var total: float = heights[0]+heights[1]+heights[2]
	var fit := minf(1,maxf(0,26.0+meter_growth()-gaps-Style.meter_padding)/maxf(total,1))
	var rows: Array[Rect2] = []
	var y := 23.0
	for j: int in 3:
		rows.append(Rect2(56,y,178,heights[j]*fit))
		y += heights[j]*fit+Style.gauge(METER_GAUGES[j]).get("gap",2.0)
	return rows

# Extra panel height for taller themed rows and the theme's bottom padding
# (hud.meter_padding); 0 with today's 26 px of bars.
func meter_growth() -> int:
	var total := Style.meter_padding
	for j: int in 3:
		total += Style.gauge_height(METER_GAUGES[j])+(Style.gauge(METER_GAUGES[j]).get("gap",2.0) if j<2 else 0.0)
	return clampi(ceili(total-26),0,METER_GROWTH)

func meter(i: int) -> void:
	var s := game.state
	var u: Unit = s.units[i]
	var flow := T.economy(s,i)
	var net: int = flow.income-flow.upkeep
	var gems: int = s.board.owners.values().count(i)
	var deficit := s.mp[i]+net<0
	var active := game.actor!=null and game.actor.side==i
	var tall := 52+meter_growth()
	panel(size.x-352,218+column_gap()+(tall+6)*i,344,tall)
	unit_icon(u,6,4,44,game.actor==u)
	var hint: String = game.tip("flow")%[u.stat("magic"),gems,flow.income,flow.upkeep,flow.living.size()]
	if deficit:
		var alert := game.tip("deficit")%game.unit_name(flow.living[0])
		if active or Rect2(offset,Vector2(344,tall)).has_point(cursor):
			warning = alert
		hint += "\n"+alert
		if pulse(1.2)>0.58:
			if Style.icon("warning"):
				icon("warning",35,4,16)
			else:
				txt("!",35,13,13,14,"b")
	hint = t("gauge")+"\n"+hint+"\n"+t("net")+" %+d"%net
	zone(Rect2(0,0,344,tall),Callable(),hint)
	zone(Rect2(4,4,46,46),game.focus.bind(i),t("focus")+" "+game.unit_name(u)+("\n"+hint if deficit else ""))
	zone(Rect2(188,4,48,18),Callable(),t("crystal")+" "+str(gems)+"\n"+hint)
	var title := game.unit_name(u)
	if Style.font("body").get_string_size(game.with_side(i,title),HORIZONTAL_ALIGNMENT_LEFT,-1,11).x>128:
		title = title.get_slice(",",0).split("・")[-1]
	txt(game.with_side(i,title),56,13,128,15,"a" if i==0 else "b")
	icon("crystal",190,5,16)
	txt(str(gems),210,13,26)
	var net_label := t("hourly_net")%net
	var net_color := "b" if net<0 else ("gain" if net>0 else "mist")
	var maximum := u.stat("max_mp")
	var scale_max := maxi(maximum,maxi(flow.income,flow.upkeep))
	var current := float(s.mp[i])
	if ledger.has(i) and not instant:
		var row: Array = ledger[i]
		var f := minf(1,(elapsed-row[2])/0.28)
		if f<1:
			current = lerpf(row[0],row[1],f)
			rect(56+f*178,20,2,3,c("frost"))
			net_label = "%+d"%(row[1]-row[0])
			net_color = "frost"
	txt(net_label,242,35,92,16,net_color,true)
	var rows := meter_rows()
	for j: int in 3:
		var value: float = [current,flow.income,flow.upkeep][j]
		var color: Color = [Style.side(i,false),c("gain"),c("upkeep") if net>=0 else Color(c("b"),pulse(1.2))][j]
		var look := Style.gauge(METER_GAUGES[j])
		var area: Rect2 = rows[j]
		var inner := gauge_inner(look,area)
		gauge_part(look,"empty",inner,0,1,color,c("recess"))
		gauge_part(look,"fill",inner,0,value/scale_max,color,color)
		gauge_frame(look,area)
	# Ticks follow the MP fill's inner width and span all three rows.
	var mp_inner := gauge_inner(Style.gauge("mp"),rows[0])
	var span: float = rows[2].end.y-rows[0].position.y
	for n: int in range(10,scale_max,10):
		gauge_mark(Style.gauge("mp"),mp_inner.position.x+mp_inner.size.x*n/scale_max,rows[0].position.y,span)
	icon("mp",242,5,16)
	txt("%d/%d"%[s.mp[i],maximum],262,13,72,14,"paper",true,"digits")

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
	panel(size.x-352,158+column_gap(),344,54)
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
	divider(171,9,36,true)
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
	var dim := Vector2(344,240) if expanded else Vector2(344,144+column_gap())
	# Keep the enlarged map clear of the quick card and open drawers.
	var right := size.x-8
	if expanded:
		right = size.x-360
		if drawer>=0:
			right -= 548 if drawer==Phase.SUMMON else (368 if drawer==DETAIL else 348)
		dim.x = minf(dim.x,right-8)
	var top := (218 if drawer>=0 else 80) if expanded else 8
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
	txt(t("north")+" ↑",16,16,80,14,"paper")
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

# Extra minimap height on larger viewports shifts the panels below it.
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
	unit_icon(u,x,y,26)
	var border := Rect2(offset+Vector2(x,y),Vector2(26,26)).grow(-1)
	draw_rect(border,faded(Style.side(u.side)),false,portrait_frame_width(u))

func timeline() -> void:
	var width := size.x-492
	panel(8,8,width,64)
	var label: String = Style.terms.get("timeline",{}).get(game.lang,"")
	var start := 7.0
	if not label.is_empty():
		txt(label,8,32,88,16,"gold",true)
		divider(101,10,44,true)
		start = 109.0
	var order := T.upcoming(game.state)
	var ids: Array[int] = []
	for u: Unit in order:
		ids.append(u.serial)
	if prior_order!=ids:
		completed = prior_order[0] if not prior_order.is_empty() else -1
		order_start = elapsed if completed>=0 else -1
		prior_order = ids
	var slot := 98 if game.lang=="en" else 84
	var slide := 0.0 if instant else pow(maxf(0,1-(elapsed-order_start)/0.22),4)
	if slide>0 and completed>=0:
		alpha = slide
		plate(Rect2(start,5,slot,54),"button")
		timeline_portrait(game.state.units[completed],start+slot/2-15,13)
		alpha = 1.0
	var x := start+(slot+4)*slide
	var clock := game.state.clock
	var hour_at := clock+60-clock%60
	for i: int in order.size():
		var u: Unit = order[i]
		var wait := u.wait+u.remaining
		while hour_at<=clock+wait and x+52<width:
			rect(x+25,5,1,52,c("brass"))
			rect(x,20,50,22,c("panel"))
			txt(time_str(hour_at),x,31,50,14,"frost",true)
			zone(Rect2(x,4,50,54),Callable(),time_str(hour_at)+" · "+w("periods",period_index(hour_at))+"\n"+t("gauge"))
			if period_index(hour_at)!=period_index(hour_at-1):
				icon("night" if period_index(hour_at)==3 else "day",x+18,4,14)
			if game.actor:
				var flow := T.economy(game.state,game.actor.side)
				if game.state.mp[game.actor.side]+flow.income<flow.upkeep:
					draw_circle(offset+Vector2(x+25,50),4,c("b"))
			x += 52
			hour_at += 60
		var d := slot
		if hour_at<=clock+wait or x+d>width-4:
			break
		var active := u==game.actor and game.phase!=Phase.PLAY
		plate(Rect2(x,5,d,54),"button","gold" if active else "bronze")
		rect(x+5,6,d-10,3,Style.side(u.side))
		if u.master():
			draw_rect(Rect2(offset+Vector2(x-1,3),Vector2(d+2,58)),Style.side(u.side),false,3)
		if active:
			draw_rect(Rect2(offset+Vector2(x+2,7),Vector2(d-4,50)),c("gold"),false,1)
		timeline_portrait(u,x+d/2-13,10)
		if not u.master():
			icon(Style.ELEMENTS[u.element()],x+d-19,25,14)
		if u.remaining>0:
			icon("status_"+Style.STATUS[u.flags&7],x+d-19,10,14)
		if Style.gauge("hp_timeline").is_empty():
			rect(x+5,36,(d-10)*u.hp/10.0,3,Style.side(u.side))
		else:
			hp_bar(x+5,36,d-10,u,u.hp,3,"hp_timeline")
		txt(t("active") if active else t("wait_time")%wait,x+2,48,d-4,14,"gold" if active else "mist",true)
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
		zone(Rect2(left,top-7,WIDTH,14),Callable(),"%s  %d %+d = %d"%[label,base,delta,base+delta]+"   "+game.tip_line("stats",i))

# Named units never gain experience, so they show the level alone.
func level_text(u: Unit) -> String:
	if B.named(u.id):
		return t("level")+" %d"%u.level
	return t("level")+" %d   "%u.level+t("experience")+" %d/100"%u.sat

# Third-party units cost nobody MP, so their summon cost and upkeep read 0.
func upkeep_of(u: Unit) -> int:
	return 0 if u.side>=2 else u.upkeep()

func right_text(value: String,end: float,y: float,px: int,color: String = "paper") -> void:
	px = maxi(px,minimum_text_size)
	var width := Style.font("body").get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	txt(value,end-width,y,width,px,color)

func quick_stats(u: Unit,top: float,row_height: float) -> void:
	for i: int in STAT_KEYS.size():
		var left := 16+i%2*164
		var y := top+i/2*row_height
		var key: String = STAT_KEYS[i]
		var base := u.stat(key)
		var value := u.stat(key,game.field.state.period())
		var label := w("stat_names",i)
		txt(label,left,y,122,15,"mist")
		right_text(str(value),left+148,y,16,"gain" if value>base else ("b" if value<base else "paper"))
		zone(Rect2(left,y-row_height/2,148,row_height),Callable(),"%s  %d %+d = %d   "%[label,base,value-base,value]+game.tip_line("stats",i))

# HP lamps centred where today's bar of height sits; a themed height keeps that centre.
func hp_bar(x: float,y: float,width: float,u: Unit,after: int,height: float = 8,kind: String = "hp") -> void:
	var look := Style.gauge(kind)
	if look.has("height"):
		y += (height-look.height)/2
		height = look.height
	var side := Style.side(u.side)
	# A predicted loss is drawn light and pulsing with an attack-coloured edge,
	# so it shows against either side's colour; a gain stays green.
	var loss := after<u.hp
	var change := Color(c("paper"),pulse(0.9)) if loss else c("gain")
	var low := mini(u.hp,after)
	var high := maxi(u.hp,after)
	var inner := gauge_inner(look,Rect2(x,y,width,height))
	# Ten cells across the inner width; themed cells end flush with it.
	var gap: float = look.get("gap",1.0)
	var pitch := inner.size.x/10 if look.is_empty() else (inner.size.x+gap)/10
	if look.is_empty() or look.segments:
		for i: int in 10:
			var cell := Rect2(inner.position.x+i*pitch,inner.position.y,maxf(pitch-gap,1),inner.size.y)
			var changing := i>=low and i<high
			if look.is_empty():
				if changing and loss:
					rect(cell.position.x,cell.position.y,cell.size.x,cell.size.y,c("recess"))
				rect(cell.position.x,cell.position.y,cell.size.x,cell.size.y,change if changing else (side if i<u.hp else c("recess")))
			elif changing:
				gauge_part(look,"fill",cell,0,1,change,change,true)
			else:
				gauge_part(look,"fill" if i<u.hp else "empty",cell,0,1,side,side if i<u.hp else c("recess"))
			if changing and loss:
				loss_edge(cell)
	else:
		gauge_part(look,"empty",inner,0,1,side,c("recess"))
		gauge_part(look,"fill",inner,0,low/10.0,side,side)
		gauge_part(look,"fill",inner,low/10.0,high/10.0,change,change,true)
		if loss:
			loss_edge(Rect2(inner.position.x+inner.size.x*low/10.0,inner.position.y,inner.size.x*(high-low)/10.0,inner.size.y))
	gauge_frame(look,Rect2(x,y,width,height))

func loss_edge(cell: Rect2) -> void:
	draw_rect(Rect2(offset+cell.position,cell.size).grow(-0.5),faded(c("attack")),false,1)

func quick_cell() -> Vector2i:
	var f := game.field
	if game.phase==Phase.ACTION and game.aim!=Grid.NONE:
		return game.aim
	if f.located>=0:
		return f.state.units[f.located].pos
	if f.hover==Grid.NONE and game.actor:
		return f.state.units[game.subject()].pos
	return f.hover

func movement_line(p: Vector2i) -> String:
	var board := game.field.state.board
	var tile := board.tile(p)
	var profile: Dictionary = B.creatures.get(game.actor.id,{})
	var cost := Movement.cost(tile,profile,true)
	if cost<0:
		var transit := Movement.cost(tile,profile,false)
		if transit<0:
			return t("impassable") if Style.terms.has("impassable") else t("landing")+" ×"
		return (t("transit_only") if Style.terms.has("transit_only") else w("movement",4))+" %d"%transit
	var line := t("landing")+" %d"%cost
	if game.phase==Phase.MOVE:
		if game.routes.stops.has(p):
			var label := t("route_cost") if Style.terms.has("route_cost") else t("cost")
			line += "   ·   %s %d/%d"%[label,game.routes.stops[p],game.actor.stat("move")]
		else:
			line += "   ·   "+(t("unreachable") if Style.terms.has("unreachable") else "×")
	return line

func preview_hp(u: Unit) -> int:
	if game.phase in [Phase.ACTION,Phase.TARGET,Phase.FACE]:
		for event: Dictionary in game.forecast:
			if event.unit==u.serial and event.type=="hp":
				return event.hp
		# Landing damage may only be present on the battlefield overlay.
		return u.hp-game.field.losses.get(u.serial,0)
	return u.hp

func quick(y: float) -> void:
	var f := game.field
	var s := f.state
	var p := quick_cell()
	if not s.board.contains(p):
		return
	var height := size.y-y-8
	height = minf(height,556)
	var gap := (height-376)/9
	var tile := s.board.tile(p)
	var u := s.at(p)
	panel(size.x-352,y,344,92+gap)
	image(Terrain.top(tile),12,8,48)
	image(Style.art("frame_portrait_ring"),12,8,48)
	var title := t("crystal") if s.board.crystal(p) else w("terrain",tile)
	txt(title,70,20,116,17,"gold")
	right_text("(%d, %d)"%[p.x,p.y],330,20,12,"mist")
	var damage := t("damage")%[s.board.elevation(p),B.terrain[tile].damage_pct]
	txt(damage,70,43,260,14)
	var hint := title+"   "+damage
	if s.board.crystal(p):
		var owner: int = s.board.owners.get(p,-1)
		# Owners are only ever sides 0 and 1: third parties claim for their ally.
		var tag := (t("neutral") if owner<0 else game.side_label(owner))+" "+t("tile_healing")
		if owner>=0 and game.side_label(owner).is_empty():
			# No side numbers: a swatch in the owner's colour, and the owner's name in the tooltip.
			rect(188,15,10,10,Style.side(owner))
			txt(t("tile_healing"),202,20,72,12,"gain")
			tag = game.side_name(owner)+" "+t("tile_healing")
		else:
			txt(tag,188,20,86,12,"gain")
		hint += "\n"+tag+"   "+game.tip("crystal")
	elif tile==5 or (u and A.stranded(s,u)):
		icon("warning",186,10,20)
		hint += "\n"+(t("poison") if tile==5 else t("stranded"))
	if game.phase==Phase.MOVE and game.commands.has(p):
		hint += "\n"+t("height_diff")+" %+d"%(s.board.elevation(p)-s.board.elevation(game.actor.pos))
	zone(Rect2(8,8,328,48),Callable(),hint)
	divider(12,57,320)
	if game.actor:
		var mover: Dictionary = B.creatures.get(game.actor.id,{})
		icon("move_"+Style.MOVES[mover.get("movement",B.tuning.master_movement)],14,63+gap/2,22)
		txt(movement_line(p),44,74+gap/2,286,14,"move")
		zone(Rect2(12,58,320,28+gap),Callable(),game.unit_name(game.actor)+" · "+game.tip("move_cost"))

	panel(size.x-352,y+100+gap,344,height-100-gap)
	if not u:
		txt(t("landing"),16,24,312,16,"gold")
		for i: int in Style.MOVES.size():
			var cost := Movement.cost(tile,{"movement":i},true)
			var row := 52+i*(34+gap*1.6)
			if i%2==0:
				rect(12,row-16,320,32,c("recess"))
			icon("move_"+Style.MOVES[i],20,row-12,24)
			txt(w("movement",i),56,row,212,15)
			right_text("×" if cost<0 else str(cost),316,row,16,"low" if cost<0 else "move")
		paragraph(game.tip("move_cost"),18,214+8*gap,308,3,13,"mist")
		zone(Rect2(12,36,320,170+8*gap),Callable(),game.tip("move_cost"))
		return

	unit_icon(u,12,12,72,u==f.active)
	rect(10,12,3,72,Style.side(u.side))
	var name_text := game.with_side(u.side,game.unit_name(u))
	txt(name_text,94,24,163,17,Style.side_key(u.side))
	zone(Rect2(12,12,244,24),Callable(),name_text+" · "+Style.trajectory(u.basic(),game.lang))
	analysis_button(A.INFO,264,12,68,24,u.serial)
	txt(game.classes[u.id].name[game.lang] if u.master() else level_text(u),94,49,238,14,"mist")
	var after := preview_hp(u)
	hp_bar(94,69,144,u,after)
	right_text("HP %d → %d"%[u.hp,after] if after!=u.hp else "HP %d/10"%u.hp,330,73,14)
	var row := 104+gap
	icon("clock",14,row-10,20)
	txt(t("next_action")%(u.wait+u.remaining),42,row,180,13,"frost")
	if u.remaining:
		icon("status_"+Style.STATUS[u.flags&7],222,row-10,20)
		txt(w("status",u.flags&7)+" "+t("minutes")%u.remaining,246,row,86,13,"low")
		zone(Rect2(220,row-12,112,24),Callable(),w("status",u.flags&7)+" "+t("minutes")%u.remaining+" · "+game.tip("status"))
	var cycle: int = B.creatures.get(u.id,{}).get("cycle",0)
	var element := u.element()
	row += 26+gap
	if element!=0:
		icon(Style.ELEMENTS[element],14,row-10,20)
		txt(w("elements",element),40,row,50,14)
		txt(BADGES.strong,94,row,16,13,"move")
		icon(Style.ELEMENTS[Combat.beats(element)],114,row-10,20)
		txt(BADGES.weak,144,row,16,13,"b")
		icon(Style.ELEMENTS[Combat.beats(element,true)],164,row-10,20)
	else:
		txt(w("elements",0),16,row,166,14,"mist")
	zone(Rect2(12,row-12,180,24),Callable(),matchup(element)+"\n"+game.tip("element"))
	icon(["clock","day","night"][cycle],222,row-10,20)
	var bonus: int = B.cycle[cycle][s.period()]
	txt(w("cycle",cycle)+" %+d"%bonus,246,row,86,13,"mist")
	zone(Rect2(220,row-12,112,24),Callable(),w("cycle",cycle)+" %+d"%bonus+"\n"+game.tip("cycle"))
	row += 28+gap
	var step := 24+gap
	for i: int in [0,2,4]:
		rect(10,row+(i-0.5)*step,324,step,c("recess"))
	quick_stats(u,row,step)
	row += 3*step
	icon("act_attack",16,row-10,20)
	txt(t("reach")%u.basic().range,44,row,120,14)
	zone(Rect2(12,row-12,154,24),Callable(),Style.trajectory(u.basic(),game.lang))
	var movement: int = B.creatures.get(u.id,{}).get("movement",B.tuning.master_movement)
	icon("move_"+Style.MOVES[movement],180,row-10,20)
	txt(w("movement",movement),208,row,120,14)
	row += step
	txt(t("direction_label")+w("direction",u.facing),16,row,148,14,"mist")
	if u.master():
		right_text("%s %d/%d"%[t("mp"),s.mp[u.side],u.stat("max_mp")],328,row,14,"magic")
	else:
		txt(t("upkeep"),180,row,90,14,"mist")
		right_text("%d %s"%[upkeep_of(u),t("mp")],328,row,13,"low")

func analysis_button(i: int,x: float,y: float,width: float,height: float,id: int = -1) -> void:
	var label := w("layers",i)
	var show_icon := width>=100 and Style.font("body").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,minimum_text_size).x<=width-32
	button(label,x,y,width,height,game.analyze.bind(i,id),game.layer.y==i,true,ICONS[i] if show_icon else "",game.tip_line("analyses",i),Style.terms.hotkeys.layers[i])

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
	panel(size.x-476,8,54,54)
	cycle_ring(Vector2(27,27),16,14)
	zone(Rect2(0,0,54,54),toggle_cycle,t("toggle_cycle")+"\n"+game.tip("element"),"cycle")
	if drawer<0 and not expanded and (cycle_pinned or Rect2(offset,Vector2(54,54)).has_point(cursor)):
		cycle_panel(size.x-550,80)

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
