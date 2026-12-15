extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")

func test_card_movement() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var s := battle()
	ui.field.state = s
	ui.actor = s.units[0]
	ui.phase = Battle.Phase.MOVE
	ui.routes = M.routes(s,ui.actor)
	var before := snapshot(s)
	var p := Vector2i.ONE
	assert(ui.hud.movement_line(p).contains(ui.term("route_cost")))
	assert(ui.hud.movement_line(Vector2i(5,3)).contains(ui.term("unreachable")))
	assert(ui.hud.movement_line(Vector2i(2,0)).contains(ui.term("impassable")))
	ui.phase = Battle.Phase.ACTION
	assert(not ui.hud.movement_line(p).contains(ui.term("route_cost")))
	assert(before==snapshot(s))
	ui.actor = s.create(0,"sky_1",p)
	assert(ui.hud.movement_line(Vector2i(4,0)).contains(ui.term("transit_only")))
	ui.free()
	return true

func test_card_hp_preview() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var u := ui.state.units[0]
	u.hp = 6
	ui.phase = Battle.Phase.ACTION
	ui.field.losses[u.serial] = 3
	assert(ui.hud.preview_hp(u)==3)
	ui.phase = Battle.Phase.TARGET
	ui.forecast = [{"type":"hp","unit":1,"hp":4},{"type":"hp","unit":0,"hp":8}]
	assert(ui.hud.preview_hp(u)==8 and u.hp==6)
	ui.phase = Battle.Phase.PLAY
	assert(ui.hud.preview_hp(u)==6)
	ui.free()
	return true

func test_hud_focus_and_layout() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var before := snapshot(ui.state)
	var foe := ui.state.units[1]
	var empty: Vector2i = ui.commands.keys().filter(func(pos: Vector2i) -> bool: return not ui.state.at(pos))[0]
	ui.field.point(empty)
	var route := ui.field.path.duplicate()
	assert(not route.is_empty() and ui.hud.quick_cell()==empty)
	ui.hud.locate(foe.serial)
	assert(ui.hud.quick_cell()==foe.pos)
	ui.hud.locate(-1)
	assert(ui.hud.quick_cell()==empty and ui.field.path==route)
	ui.field.point(foe.pos)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_RIGHT
	for compact: bool in [false,true]:
		ui.compact = compact
		ui.layout()
		var area := ui.hud.board_area()
		assert(area.position==Vector2(8,80) and area.end==ui.hud.size-Vector2(360,96))
		assert(ui.hud._has_point(Vector2(ui.hud.size.x-20,155)))
		assert(not ui.hud._has_point(area.get_center()))
		ui.hud.zones.clear()
		ui.hud.zone(Rect2(ui.hud.size.x-352,8,344,144))
		click.position = Vector2(ui.hud.size.x-20,64)*ui.hud.scale
		ui._input(click)
		assert(not ui.analysis_menu and ui.settings)
		ui.back()
	assert(snapshot(ui.state)==before)
	ui.free()
	return true

func test_hud_text_budget() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var font := Battle.Style.font("body")
	assert(font != null and font == Battle.Style.fallback_font())
	for compact: bool in [false,true]:
		ui.compact = compact
		ui.layout()
		var px := ui.hud.minimum_text_size
		assert(roundi(px*ui.hud.scale.x)>=14)
		for lang: String in ["zh","en"]:
			ui.lang = lang
			for i: int in 10:
				assert(font.get_string_size(ui.word("layers",i),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=148)
			for i: int in 6:
				var label := ui.word("stat_names",i)+" 15"
				assert(font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=[150,98,106][i%3])
			for id: String in ui.state.units[0].skills:
				var label := ui.hud.spell_info(B.spells[id])
				assert(font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=144)
	ui.free()
	return true

func test_advisor_and_phase_hover() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	ui.tutorial = ""
	var foe := ui.state.units[1]
	assert(ui.hud.quick_cell()==ui.actor.pos)
	assert(ui.hud.advisor_content()[1]==ui.tip("move"))
	ui.hud.locate(foe.serial)
	assert(ui.hud.advisor_content()[0]==ui.unit_name(foe))
	ui.hud.locate(-1)
	ui.field.point(foe.pos)
	assert(ui.hud.advisor_content()[0]==ui.unit_name(foe))
	ui.field.locked = true
	assert(ui.field.hover==Battle.Grid.NONE)
	ui.field.locked = false
	ui.select_cell(ui.actor.pos)
	ui.field.point(foe.pos)
	ui.action(4)
	assert(ui.phase==Battle.Phase.FACE and ui.field.hover==Battle.Grid.NONE)
	assert(ui.field.active.facing==ui.actor.facing)
	ui.free()
	return true

func test_hud_window_sizes() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	for resolution: Vector2 in [Vector2(1280,720),Vector2(1920,1080),Vector2(2400,1350)]:
		ui.size = resolution
		for compact: bool in [false,true]:
			ui.compact = compact
			ui.layout()
			assert(ui.hud.board_area().end.is_equal_approx(resolution/ui.hud.scale-Vector2(360,96)))
			assert(ui.hud.size.y-88-ui.hud.spell_height(6)>=80)
			for count: int in 7:
				var height := ui.hud.spell_height(count)
				assert(height>=40+count*(22+2*Battle.Style.font("body").get_height(ui.hud.minimum_text_size)))
	ui.free()
	return true
