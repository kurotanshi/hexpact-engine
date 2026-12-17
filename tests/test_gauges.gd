extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")
const Style = preload("../game/battle/skin.gd")

# A HUD that notes the text it writes and the gauge pictures it draws.
const RECORDER := """extends "res://game/battle/hud.gd"
var texts: Array[String] = []
var pictures: Array = []
var cells: Array[Rect2] = []
var lines: Array = []
var recording := false
var fills: Array[Color] = []
var edges := 0
func txt(value: String, x: float, y: float, width: float, px: int = 13, color: String = "paper", center: bool = false, role: String = "body") -> void:
	texts.append(value)
	lines.append([value,x,y,px])
	super(value,x,y,width,px,color,center,role)
func rect(x: float, y: float, w: float, h: float, color: Color) -> void:
	if recording:
		fills.append(color)
	super(x,y,w,h,color)
func loss_edge(cell: Rect2) -> void:
	if recording:
		edges += 1
	super(cell)
func gauge_part(look: Dictionary, key: String, area: Rect2, from: float, to: float, tint: Color, plain: Color, force: bool = false) -> void:
	if look.get(key) and to>from:
		pictures.append([look[key],force])
		if area.size.y==8 and cells.size()<10:
			cells.append(area)
	super(look,key,area,from,to,tint,plain,force)
func gauge_frame(look: Dictionary, area: Rect2) -> void:
	if look.get("frame"):
		pictures.append([look.frame.texture,false])
	super(look,area)
func gauge_mark(look: Dictionary, x: float, y: float, height: float) -> void:
	if look.get("tick"):
		pictures.append([look.tick,false])
	super(look,x,y,height)
"""

const SKINS := {
	"hp":{"fill":"icon_day","empty":"icon_night","frame":"frame_button","tint":true,"segments":true},
	"hp_timeline":{"fill":"icon_clock","crop":true},
	"mp":{"fill":"icon_mp","frame":"frame_drawer","margins":[6,3,6,3],"tint":true,"tick":"icon_pin"},
	"income":{"fill":"icon_earth"},
	"upkeep":{"fill":"icon_fire","empty":"icon_water"},
}

func recorder() -> GDScript:
	var script := GDScript.new()
	script.source_code = RECORDER
	script.reload()
	return script

# A battle screen in the tree with the recording HUD, drawn a few frames.
func drawn_battle() -> Battle:
	var ui := Battle.new()
	ui.hud.free()
	ui.hud = recorder().new()
	ui.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(ui)
	ui.begin()
	return ui

func frames(count: int = 3) -> void:
	for i: int in count:
		await (Engine.get_main_loop() as SceneTree).process_frame

func test_gauge_settings() -> bool:
	assert(Style.gauges.is_empty() and Style.side_numbers)
	var looks := Style.read_gauges(SKINS)
	assert(looks.keys().size()==5 and looks.hp.fill==Style.art("icon_day") and looks.hp.tint and looks.hp.segments and not looks.hp.crop)
	# Without margins, a frame takes its picture's row in nine_slice.json.
	assert(looks.hp.frame.texture_margin_left==Style.margins.frame_button.left and looks.mp.frame.texture_margin_top==3)
	assert(not looks.hp.frame.draw_center and looks.mp.tick==Style.art("icon_pin") and looks.hp_timeline.crop)
	assert(not looks.income.tint and not looks.income.has("frame"))
	# Bad entries and missing pictures fall back to plain bars.
	var bad := Style.read_gauges({"shield":{"fill":"icon_day"},"mp":3,"hp":{"fill":"missing_picture","frame":"icon_day","margins":[1,2],"tint":"yes"}})
	assert(bad.keys()==["hp"] and not bad.hp.has("fill") and bad.hp.frame.texture_margin_left==0 and not bad.hp.tint)
	assert(Style.read_gauges([]).is_empty() and Style.read_gauges(null).is_empty())
	# The timeline sliver uses the HP look unless it has its own.
	var saved: Dictionary = Style.gauges
	Style.gauges = {"hp":looks.hp}
	var shared: bool = Style.gauge("hp_timeline").fill==looks.hp.fill and Style.gauge("mp").is_empty()
	Style.gauges = looks
	var own: bool = Style.gauge("hp_timeline")==looks.hp_timeline
	Style.gauges = saved
	assert(shared and own)
	assert(not Style.read_side_numbers({"side_numbers":false}) and Style.read_side_numbers(null))
	assert(Style.read_side_numbers({"side_numbers":"no"}) and Style.read_side_numbers({}))
	return true

# The art targets from #56: MP 12 px with 1 px rails and 10 px caps,
# income and upkeep 7 px with 8 px caps, HP 10 px with 9 px caps and 1 px gaps.
const TARGET := {
	"mp":{"frame":"frame_drawer","margins":[10,1,10,1],"height":12},
	"income":{"frame":"frame_drawer","margins":[8,1,8,1],"height":7},
	"upkeep":{"frame":"frame_drawer","margins":[8,1,8,1],"height":7},
	"hp":{"frame":"frame_drawer","margins":[9,1,9,1],"height":10,"segments":true,"gap":1},
	"hp_timeline":{"height":4},
}

# Heights lay the panel out, fill sits inside the frame, and HP keeps its centre.
func test_gauge_height_and_inset() -> bool:
	var saved: Dictionary = Style.gauges
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var hud: Variant = ui.hud
	var plain: Array[Rect2] = hud.meter_rows()
	var ok: bool = hud.meter_growth()==0 and plain==[Rect2(56,23,178,10),Rect2(56,35,178,6),Rect2(56,43,178,6)]
	Style.gauges = Style.read_gauges(TARGET)
	var rows: Array[Rect2] = hud.meter_rows()
	ok = ok and hud.meter_growth()==4 and rows==[Rect2(56,23,178,12),Rect2(56,37,178,7),Rect2(56,46,178,7)]
	# Visible fill 10, 5 and 5 px, between the caps: full reaches the caps' inner edge.
	var inner: Array = [hud.gauge_inner(Style.gauge("mp"),rows[0]),hud.gauge_inner(Style.gauge("income"),rows[1]),hud.gauge_inner(Style.gauge("upkeep"),rows[2])]
	ok = ok and inner[0]==Rect2(66,24,158,10) and inner[1]==Rect2(64,38,162,5) and inner[2].size.y==5
	var hp: Rect2 = hud.gauge_inner(Style.gauge("hp"),Rect2(94,68,144,10))
	ok = ok and hp==Rect2(103,69,126,8) and Style.gauge_height("hp_timeline")==4
	# inset false keeps the whole gauge under its frame.
	Style.gauges = Style.read_gauges({"mp":{"frame":"frame_drawer","margins":[10,1,10,1],"inset":false}})
	ok = ok and hud.gauge_inner(Style.gauge("mp"),Rect2(56,23,178,10))==Rect2(56,23,178,10)
	# Very tall rows are squeezed to the growth limit; row gaps come from the theme.
	Style.gauges = Style.read_gauges({"mp":{"height":16,"gap":4},"income":{"height":16},"upkeep":{"height":16}})
	rows = hud.meter_rows()
	ok = ok and hud.meter_growth()==hud.METER_GROWTH and is_equal_approx(rows[2].end.y-rows[0].position.y,26+hud.METER_GROWTH)
	ok = ok and is_equal_approx(rows[1].position.y-rows[0].end.y,4)
	ok = ok and Style.read_gauges({"mp":{"height":40,"gap":20}}).mp.keys().all(func(key: String) -> bool: return not key in ["height","gap"])
	Style.gauges = saved
	ui.free()
	return ok

func test_side_numbers_shown_by_default() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var master := ui.unit_name(ui.state.units[1])
	var ok: bool = ui.with_side(0,"x")==ui.term("player_number")%1+"  x" and ui.side_name(1)==ui.term("player_number")%2
	ok = ok and ui.winner_text()==ui.term("wins")%(ui.state.winner+1) and ui.side_label(2)==ui.term("third_party")
	ok = ok and ui.winner_key()=="paper" and Style.numbered_wins(true).is_empty()
	var saved: Dictionary = Style.terms.player_number
	Style.terms.player_number = {"zh":"","en":""}
	# An empty term means no prefix, and a term without %d is used as it is.
	ok = ok and ui.with_side(0,"x")=="x" and ui.side_name(1)==master
	ok = ok and Style.numbered_wins(true).size()==2
	Style.terms.player_number = {"zh":"軍","en":"Army"}
	ok = ok and ui.side_label(0)==ui.term("player_number")
	Style.terms.player_number = saved
	ui.free()
	return ok

# Gauge pictures on all three gauge sites, with the HP preview still coloured.
func test_gauge_skins_draw() -> bool:
	var saved: Dictionary = Style.gauges
	Style.gauges = Style.read_gauges(SKINS)
	var ui := drawn_battle()
	var hud: Variant = ui.hud
	var u: Variant = ui.state.units[0]
	u.hp = 6
	var edge := [0.0]
	var preview := func() -> void:
		hud.offset = Vector2.ZERO
		hud.cells.clear()
		hud.hp_bar(0,0,100,u,u.hp-3)
		edge[0] = hud.gauge_inner(Style.gauge("hp"),Rect2(0,0,100,8)).end.x
	hud.draw.connect(preview)
	await frames()
	var seen: Array = hud.pictures.map(func(entry: Array) -> Texture2D: return entry[0])
	var ok := true
	for name: String in ["icon_day","icon_night","frame_button","icon_clock","icon_mp","frame_drawer","icon_pin","icon_earth","icon_water"]:
		if not Style.art(name) in seen:
			printerr("gauge picture not drawn: ",name)
			ok = false
	ok = ok and hud.pictures.any(func(entry: Array) -> bool: return entry[0]==Style.art("icon_day") and entry[1])
	ok = ok and hud.cells.size()>=10 and is_equal_approx(hud.cells[9].end.x,edge[0])
	hud.draw.disconnect(preview)
	ui.free()
	Style.gauges = saved
	return ok

# Without gauges the plain bars are drawn: no picture at all.
func test_plain_gauges_unchanged() -> bool:
	var ui := drawn_battle()
	await frames()
	var ok: bool = ui.hud.pictures.is_empty() and ui.hud.texts.any(func(line: String) -> bool: return line.begins_with(ui.term("player_number")%1))
	ui.free()
	return ok

func numbered(line: String) -> bool:
	return RegEx.create_from_string("\\bP[12]\\b").search(line)!=null

func test_hidden_side_numbers() -> bool:
	Style.side_numbers = false
	var ui := drawn_battle()
	var s: State = ui.state
	var crystal: Vector2i = s.board.owners.keys()[0]
	s.board.owners[crystal] = 1
	await frames()
	var ok: bool = not ui.hud.texts.is_empty() and not ui.hud.texts.any(numbered)
	ok = ok and not ui.hud.zones.any(func(zone: Dictionary) -> bool: return numbered(zone.hint))
	ok = ok and ui.hud.texts.has(ui.unit_name(s.units[0]))
	# The crystal card shows a swatch, and its tooltip names the owner.
	ui.field.hover = crystal
	ui.hud.texts.clear()
	await frames()
	ok = ok and ui.hud.texts.has(ui.term("tile_healing")) and not ui.hud.texts.any(numbered)
	ok = ok and ui.hud.zones.any(func(zone: Dictionary) -> bool: return zone.hint.contains(ui.unit_name(s.units[1])+" "+ui.term("tile_healing")))
	# The setup screen and the log use names, the third party keeps its word.
	ok = ok and ui.with_side(1,"x")=="x" and ui.side_name(0)==ui.unit_name(s.units[0]) and ui.side_label(2)==ui.term("third_party")
	var wins: Dictionary = Style.terms.wins
	Style.terms.wins = {"zh":"%s 勝利","en":"%s wins"}
	s.winner = 1
	ok = ok and ui.winner_text()==ui.term("wins")%ui.unit_name(s.units[1])
	# Both masters may share a name, so the banner takes the winner's colour.
	ok = ok and ui.winner_key()=="b" and Style.numbered_wins(false).is_empty()
	# A wins line with neither %s nor %d is shown as written.
	Style.terms.wins = {"zh":"勝負已分","en":"Battle over"}
	ok = ok and ui.winner_text()==ui.term("wins")
	# The default "P%d wins" would still show the number, so it is reported.
	Style.terms.wins = wins
	ok = ok and Style.numbered_wins(false).size()==2
	ui.free()
	Style.side_numbers = true
	return ok

# #59: summon cards get room, a red side's HP loss shows, and the status
# panel can keep padding under its last gauge row.
func test_summon_cards_have_room() -> bool:
	var ui := drawn_battle()
	for cell: Vector2i in ui.commands:
		if cell!=ui.actor.pos and ui.commands[cell].any(func(cmd: Dictionary) -> bool: return cmd.kind=="summon"):
			ui.select_cell(cell)
			break
	ui.change(Battle.Phase.SUMMON)
	await frames()
	var hud: Variant = ui.hud
	if hud.summon_list.is_empty():
		ui.free()
		return false
	var id: String = hud.summon_list[0]
	var reach := Battle.Style.trajectory(Battle.B.basics[Battle.B.creatures[id].basic],ui.lang)
	var found: Array = hud.lines.filter(func(entry: Array) -> bool: return entry[0]==reach)
	var stats: Array = hud.lines.filter(func(entry: Array) -> bool: return entry[0].begins_with(ui.word("stat_names",0)+" "))
	var line: Array = found[0] if not found.is_empty() else ["",0,0,0]
	var ok: bool = hud.VISIBLE_ROWS*hud.ROW_HEIGHT<=372 and hud.ROW_HEIGHT>=120 and line[1]>=69 and line[3]>=12
	# Rows in a card sit at least 18 px apart, and stats use 12 px text.
	ok = ok and stats.size()>=1 and stats[0][3]>=12 and line[2]-stats[0][2]>=18*2
	ui.free()
	return ok

func test_red_side_hp_loss_is_marked() -> bool:
	var ui := drawn_battle()
	var hud: Variant = ui.hud
	var red: Variant = ui.state.units[1]
	red.hp = 8
	var draw := func() -> void:
		hud.offset = Vector2.ZERO
		hud.fills.clear()
		hud.edges = 0
		hud.recording = true
		hud.hp_bar(0,0,100,red,5)
		hud.recording = false
	hud.draw.connect(draw)
	await frames()
	hud.draw.disconnect(draw)
	var attack := Battle.Style.c("attack")
	var side := Battle.Style.side(1)
	# Three lost cells: light, not the attack colour, each with an edge.
	var light: Array = hud.fills.filter(func(color: Color) -> bool: return color.v>0.9 and color.s<0.2)
	var ok: bool = hud.edges==3 and light.size()==3 and not hud.fills.has(attack) and hud.fills.count(side)==5
	ui.free()
	return ok

func test_meter_padding() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var hud: Variant = ui.hud
	var saved_pad: float = Style.meter_padding
	var saved: Dictionary = Style.gauges
	var ok: bool = Style.read_meter_padding({"meter_padding":2})==2 and Style.read_meter_padding(null)==0 and Style.read_meter_padding({"meter_padding":20})==0
	# Today the last row clears the bottom by 3 px; 2 px of padding makes it 5.
	ok = ok and 52+hud.meter_growth()-hud.meter_rows()[2].end.y==3
	Style.meter_padding = 2
	ok = ok and hud.meter_growth()==2 and 52+hud.meter_growth()-hud.meter_rows()[2].end.y==5
	Style.gauges = Style.read_gauges(TARGET)
	ok = ok and hud.meter_growth()==6 and 52+hud.meter_growth()-hud.meter_rows()[2].end.y==5
	Style.gauges = saved
	Style.meter_padding = saved_pad
	ui.free()
	return ok
