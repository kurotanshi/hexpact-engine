extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")
const Zones = preload("../game/battle/analysis.gd")
const Grid = preload("../game/battle/grid.gd")

class InstantBattle extends Battle:
	# The test runner exercises the real input and command pipeline outside the scene tree.
	func animate(_old: State, _events: Array, _spell_area: Array[Vector2i] = []) -> void:
		pass

func test_board_actions_avoid_targets() -> bool:
	var safe := Rect2(8,70,1000,570)
	var anchor := Vector2(500,300)
	var occupied: Array[Rect2] = [Rect2(470,316,60,90),Rect2(470,170,60,80)]
	for position: Vector2 in [safe.position,anchor,safe.end]:
		for width: int in [210,278,258,342]:
			var tray := Battle.Hud.action_tray(position,safe,width,occupied)
			assert(tray.has_area() and safe.encloses(tray))
			assert(not tray.has_point(position))
			for unit_rect: Rect2 in occupied:
				assert(not tray.intersects(unit_rect))
	assert(not Battle.Hud.action_tray(anchor,safe,210,[safe]).has_area())
	var hint := Battle.Hud.tray_hint_box(safe,180.0)
	assert(hint.has_area() and safe.encloses(hint) and hint.size.y==18)
	assert(hint.get_center().y>anchor.y)
	assert(not Battle.Hud.tray_hint_box(Rect2(0,0,30,12),180.0).has_area())
	const Style = preload("../game/battle/skin.gd")
	for lang: String in ["zh","en"]:
		assert("1" in Style.terms.tray_hint[lang] and "4" in Style.terms.tray_hint[lang])
		assert("Enter" in Style.terms.tips.confirm_strike[lang] or "Enter" in Style.terms.tips.action[lang])
	return true

func test_direct_attack_after_moving() -> bool:
	var ui := InstantBattle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer := ui.state.create(0,"earth_3",Vector2i(11,5))
	var ally := ui.state.create(0,"earth_1",Vector2i(13,4))
	var target := ui.state.create(1,"water_1",Vector2i(9,4))
	var far_enemy := ui.state.units[1]
	activate(ui.state,archer)
	ui.begin()
	var before := snapshot(ui.state)
	var destination := Vector2i(10,5)
	ui.select_cell(destination)
	assert(ui.phase==Battle.Phase.ACTION and ui.field.targets.has(target.pos))
	ui.inspect(target.pos)
	assert(ui.forecast.size()==1 and ui.forecast[0].unit==target.serial)
	var expected_hp: int = ui.forecast[0].hp
	assert(expected_hp<target.hp and ui.field.losses[target.serial]==target.hp-expected_hp)
	ui.inspect(Grid.NONE)
	assert(ui.field.losses.is_empty() and ui.forecast.is_empty())
	for unit: Unit in [ally,far_enemy]:
		ui.select_cell(unit.pos)
		assert(ui.selected_unit==unit.serial and ui.phase==Battle.Phase.ACTION)
	ui.action(1)
	ui.select_cell(target.pos)
	assert(ui.phase==Battle.Phase.FACE)
	ui.back()
	ui.back()
	assert(ui.phase==Battle.Phase.ACTION and snapshot(ui.state)==before)
	ui.select_cell(target.pos)
	assert(ui.phase==Battle.Phase.ACTION and ui.aim==target.pos and snapshot(ui.state)==before)
	assert(ui.forecast.size()==1 and ui.forecast[0].unit==target.serial and ui.forecast[0].hp==expected_hp)
	assert(ui.field.losses[target.serial]==target.hp-expected_hp and ui.selected_unit==target.serial)
	ui.inspect(Grid.NONE)
	assert(ui.aim==target.pos and ui.forecast[0].hp==expected_hp)
	ui.key(KEY_ESCAPE)
	assert(ui.phase==Battle.Phase.ACTION and ui.aim==Grid.NONE and ui.forecast.is_empty() and snapshot(ui.state)==before)
	ui.select_cell(target.pos)
	ui.open_unit(ally.pos)
	assert(ui.inspected==ally.serial and ui.aim==target.pos and snapshot(ui.state)==before)
	ui.back()
	ui.select_cell(ally.pos)
	assert(ui.aim==Grid.NONE and ui.selected_unit==ally.serial and ui.phase==Battle.Phase.ACTION and snapshot(ui.state)==before)
	ui.select_cell(target.pos)
	ui.select_cell(target.pos)
	assert(archer.pos==destination and archer.facing==H.direction(destination,target.pos))
	assert(target.hp==expected_hp)
	ui.free()
	return true

func test_direct_attack_confirms_with_enter() -> bool:
	var ui := InstantBattle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer := ui.state.create(0,"earth_3",Vector2i(11,5))
	var target := ui.state.create(1,"water_1",Vector2i(9,4))
	var other := ui.state.create(1,"earth_1",Vector2i(11,4))
	activate(ui.state,archer)
	ui.begin()
	var destination := Vector2i(10,5)
	ui.select_cell(destination)
	ui.field.point(target.pos)
	ui.select_cell(target.pos)
	assert(ui.aim==target.pos and ui.options.has(other.pos))
	ui.field.point(other.pos)
	assert(ui.hud.quick_cell()==other.pos and ui.forecast[0].unit==other.serial)
	assert(ui.selected_unit==other.serial and ui.field.losses.has(other.serial))
	assert(not ui.field.losses.has(target.serial))
	var expected_hp: int = ui.forecast[0].hp
	assert(expected_hp<other.hp)
	ui.field.point(Grid.NONE)
	assert(ui.hud.quick_cell()==other.pos and ui.forecast[0].unit==other.serial)
	ui.field.point(other.pos)
	ui.key(KEY_ENTER)
	assert(ui.phase!=Battle.Phase.ACTION and other.hp==expected_hp and target.hp==10)
	assert(archer.facing==H.direction(destination,other.pos))
	ui.free()
	return true

func test_single_click_attack() -> bool:
	var ui := InstantBattle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer := ui.state.create(0,"earth_3",Vector2i(11,5))
	var target := ui.state.create(1,"water_1",Vector2i(9,4))
	activate(ui.state,archer)
	ui.begin()
	var destination := Vector2i(10,5)
	ui.click_attack = true
	ui.select_cell(destination)
	ui.inspect(target.pos)
	var expected_hp: int = ui.forecast[0].hp
	assert(expected_hp<target.hp)
	ui.select_cell(target.pos)
	assert(ui.phase!=Battle.Phase.ACTION and ui.aim==Grid.NONE and target.hp==expected_hp)
	ui.free()
	return true

func test_board_roles_and_option_text() -> bool:
	const Field = preload("../game/battle/field.gd")
	const Style = preload("../game/battle/skin.gd")
	const Saves = preload("../game/saves.gd")
	var s := battle()
	assert(Field.board_roles(s.units[0]).is_empty())
	assert(Field.board_roles(s.create(0,"earth_3",Vector2i(0,0)))==PackedStringArray(["ranged"]))
	assert(Field.board_roles(s.create(0,"fire_3",Vector2i(1,0)))==PackedStringArray(["ranged"]))
	assert(Field.board_roles(s.create(0,"earth_5",Vector2i(2,0)))==PackedStringArray(["heal"]))
	assert(Field.board_roles(s.create(0,"water_5",Vector2i(3,0)))==PackedStringArray(["heal"]))
	assert(Field.board_roles(s.create(0,"sky_5",Vector2i(0,1)))==PackedStringArray(["heal"]))
	assert(Field.board_roles(s.create(0,"earth_4",Vector2i(1,1)))==PackedStringArray(["cast"]))
	assert(Field.board_roles(s.create(0,"water_4",Vector2i(2,1)))==PackedStringArray(["cast"]))
	assert(Field.board_roles(s.create(0,"sky_1",Vector2i(3,1)))==PackedStringArray(["cast"]))
	assert(Saves.OPTIONS.click_attack==false and Saves.OPTIONS.depth==true)
	assert(Style.terms.click_attack.zh=="單擊攻擊" and Style.terms.click_attack.en=="Single-click attack")
	assert(Style.terms.depth.zh=="景深" and "Depth" in Style.terms.depth.en)
	assert(Style.terms.roles.zh.heal=="治療" and Style.terms.roles.en.ranged=="Ranged" and Style.terms.roles.zh.cast=="施法")
	return true

func test_depth_modes() -> bool:
	const Lens = preload("../game/battle/lens.gd")
	var world := Node3D.new()
	var lens := Lens.new()
	world.add_child(lens)
	lens.configure()
	lens.pixels = Vector2(320,180)
	lens.ratio = Vector2.ONE
	lens.extent = Vector3(12,0,10)
	lens.position = Vector3(6,14,20)
	lens.focus(Vector3(6,0,5),0)
	assert(lens.post.get_shader_parameter("blur")==false)
	assert(lens.post.get_shader_parameter("edge")==false)
	lens.focus(Vector3(6,0,5),1)
	assert(lens.post.get_shader_parameter("edge")==true)
	assert(lens.post.get_shader_parameter("blur")==false)
	var board: Vector4 = lens.post.get_shader_parameter("board")
	assert(board.z>board.x and board.w>board.y)
	lens.focus(Vector3(6,0,5),2)
	assert(lens.post.get_shader_parameter("edge")==false)
	assert(lens.post.get_shader_parameter("blur")==not lens.desktop)
	if lens.desktop:
		var optics: CameraAttributesPractical = lens.attributes
		assert(optics.dof_blur_near_enabled and optics.dof_blur_far_enabled)
		assert(optics.dof_blur_far_distance>optics.dof_blur_near_distance)
	else:
		assert(lens.attributes==null)
	world.free()
	return true

func test_wait_and_choose_direction() -> bool:
	var ui := InstantBattle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var actor := ui.actor
	var destination: Vector2i = ui.commands.keys()[1]
	if destination==actor.pos:
		destination = ui.commands.keys()[0]
	ui.select_cell(destination)
	ui.action(4)
	assert(ui.phase==Battle.Phase.FACE and ui.pending.kind=="move")
	var direction := (ui.field.active.facing+1)%6
	var mouse := InputEventMouseMotion.new()
	mouse.position = Vector2(12,12)
	ui.hud.zone(Rect2(0,0,32,32),ui.commit_action.bind(direction),"","facing",direction)
	ui.hud._gui_input(mouse)
	assert(ui.field.active.facing==direction)
	ui.hud.hit(mouse.position).callback.call()
	assert(actor.pos==destination and actor.facing==direction)
	ui.free()
	return true

func test_analysis_is_read_only() -> bool:
	var s := battle()
	var u := s.create(0,"sky_2",Vector2i(2,2))
	var before := snapshot(s)
	var attack := Zones.layers(s,u.serial,Zones.ATTACK)
	var magic := Zones.layers(s,u.serial,Zones.MAGIC)
	var area := Zones.layers(s,u.serial,Zones.AREA)
	var both := Zones.layers(s,u.serial,Zones.ALL)
	assert(attack.attack.has(Vector2i(2,1)) and not attack.attack.has(u.pos))
	assert(magic.magic==area.magic and area.spread.has(u.pos))
	assert(Zones.layers(s,u.serial,Zones.MOVE).move==M.routes(s,u).stops)
	assert(Zones.layers(s,u.serial,Zones.MOVE_ATK).attack==both.attack)
	assert(Zones.layers(s,u.serial,Zones.MOVE_MAG).magic==both.magic)
	var threat: Dictionary = Zones.layers(s,u.serial,Zones.THREAT).threat
	for p: Vector2i in both.magic:
		assert(threat.has(p))
	for p: Vector2i in both.attack:
		assert(threat.has(p))
	return snapshot(s)==before

func test_threat_after_expiry_and_settlement() -> bool:
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i(1,1))
	u.remaining = 60
	u.flags |= 4
	u.wait = 0
	assert(Zones.layers(s,u.serial,Zones.MAGIC).is_empty())
	assert(Zones.layers(s,u.serial,Zones.THREAT).threat==Zones.layers(s,u.serial,Zones.MOVE_ATK).attack)
	for i: int in 10:
		s.create(0,"fire_6",Vector2i(i%6,2+i/6))
	s.mp[0] = 0
	var before := snapshot(s)
	assert(Zones.layers(s,u.serial,Zones.THREAT).is_empty())
	return before==snapshot(s)

func test_status_tide_and_cycle() -> bool:
	var s := battle()
	var u := s.create(1,"water_1",Vector2i(2,2))
	assert(not Zones.stranded(s,u))
	s.board.tide(1)
	u.id = "fire_1"
	assert(Zones.stranded(s,u))
	var ui := Battle.new()
	ui.state = s
	ui.hud.game = ui
	s.board.day_cycle_hours = 4
	for i: int in 6:
		assert(ui.hud.period_index(i*40)==[3,0,1,1,2,3][i])
	s.fixed_period = 1
	assert(ui.hud.period_index(0)==4)
	ui.hud.free()
	ui.field.free()
	ui.free()
	return true

class CommandPanel extends Battle.Hud:
	var actions: Array[StringName] = []

	func panel(_x: float, _y: float, _w: float, _h: float, _kind: String = "panel") -> void:
		actions.clear()

	func txt(_value: String, _x: float, _y: float, _width: float, _px: int = 13, _color: String = "paper", _center: bool = false, _role: String = "body") -> void:
		pass

	func button(_value: String, _x: float, _y: float, _w: float, _h: float, click: Callable,
			_primary: bool = false, _enabled: bool = true, _icon: String = "", _hint: String = "",
			_shortcut: String = "", _danger: bool = false) -> void:
		actions.append(click.get_method())

func test_analysis_menu_and_threat_toggle() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var panel := CommandPanel.new()
	panel.game = ui
	panel.commands(0)
	assert(panel.actions.count(&"toggle_threat")==1 and panel.actions.has(&"menu_toggle"))
	assert(not panel.actions.has(&"analyze") and not panel.actions.has(&"pin"))
	panel.toggle_threat()
	assert(ui.layer==Vector2i(ui.actor.serial,Zones.THREAT))
	ui.field.point(ui.state.units[1].pos)
	panel.toggle_threat()
	assert(ui.layer==Grid.NONE)
	panel.menu_toggle()
	panel.commands(0)
	assert(panel.actions.count(&"analyze")==10 and panel.actions.has(&"pin"))
	assert(not panel.actions.has(&"toggle_threat"))
	ui.back()
	assert(not ui.analysis_menu)
	panel.free()
	ui.free()
	return true

func test_analysis_shortcuts_and_pins() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var s := ui.state
	s.create(1,"earth_1",Vector2i(0,0))
	s.create(1,"water_1",Vector2i(1,0))
	var before := snapshot(s)
	ui.field.point(s.units[1].pos)
	for k: int in [KEY_T,KEY_V,KEY_E,KEY_A,KEY_G,KEY_Q]:
		ui.key(k)
		assert(ui.layer.x==1 and not ui.field.overlays.is_empty())
	ui.key(KEY_A,true)
	assert(ui.layer.y==Zones.ATTACK)
	ui.key(KEY_G,true)
	assert(ui.layer.y==Zones.MAGIC)
	ui.held = Zones.THREAT
	ui.update_hold()
	assert(ui.field.overlays[0].has("threat"))
	ui.held = -1
	ui.update_hold()
	assert(ui.field.overlays[0].has("magic"))
	ui.key(KEY_I)
	assert(ui.inspected==1)
	ui.key(KEY_I)
	for i: int in 4:
		ui.analyze(Zones.THREAT,i)
		ui.pin()
	assert(ui.pins.size()==3)
	ui.key(KEY_TAB)
	var union: Dictionary = ui.field.overlays.back().threat
	for u: Unit in s.units:
		if u.side==1:
			for p: Vector2i in Zones.layers(s,u.serial,Zones.THREAT).threat:
				assert(union.has(p))
	ui.key(KEY_C)
	assert(ui.field.overlays.is_empty() and ui.pins.is_empty())
	var ok := before==snapshot(s)
	ui.free()
	return ok

func test_facing_preview_and_cancel() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var before := snapshot(ui.state)
	ui.key(KEY_S)
	ui.key(KEY_4)
	assert(ui.phase==Battle.Phase.FACE)
	ui.inspect(H.neighbor(ui.actor.pos,0))
	assert(ui.field.active.facing==0)
	ui.key(KEY_ESCAPE)
	assert(ui.phase==Battle.Phase.ACTION)
	ui.key(KEY_ESCAPE)
	ui.key(KEY_F10)
	ui.hud.setting(0)
	assert(ui.hud.scale.is_equal_approx(Vector2.ONE*0.85))
	ui.hud.setting(1)
	assert(ui.field.instant)
	ui.hud.setting(2)
	assert(ui.click_attack)
	ui.hud.setting(3)
	assert(not ui.depth_of_field and ui.field.depth_mode==0)
	ui.hud.setting(3)
	assert(ui.depth_of_field and ui.field.depth_mode==1)
	ui.phase = Battle.Phase.PLAY
	ui.sync_depth()
	assert(ui.field.depth_mode==2)
	ui.phase = Battle.Phase.MOVE
	ui.sync_depth()
	ui.key(KEY_ESCAPE)
	assert(not ui.settings and ui.phase==Battle.Phase.MOVE)
	var ok := snapshot(ui.state)==before
	ui.free()
	return ok

func test_forecast_friendly_fire() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var u := ui.state.create(0,"sky_2",ui.commands.keys()[1])
	activate(ui.state,u)
	ui.next_turn()
	var before := snapshot(ui.state)
	ui.key(KEY_S)
	ui.key(KEY_2)
	assert(ui.phase==Battle.Phase.TARGET)
	ui.inspect(u.pos)
	assert(ui.field.friendly.has(u.pos) and ui.field.losses.has(u.serial))
	var copy := ui.state.clone()
	A.apply(copy,ui.options[u.pos])
	assert(copy.units[u.serial].hp==u.hp-ui.field.losses[u.serial])
	ui.select_cell(u.pos)
	assert(ui.field.friendly.has(u.pos))
	ui.back()
	ui.back()
	assert(ui.field.losses.is_empty())
	var ok := snapshot(ui.state)==before
	ui.free()
	return ok
