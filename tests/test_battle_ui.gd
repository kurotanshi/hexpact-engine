extends "fixture.gd"

const Grid = preload("../game/battle/grid.gd")
const Battle = preload("../game/battle/battle.gd")

func test_projection() -> bool:
	var board: Board = battle().board
	var tiles := Grid.cells(board)
	assert(Grid.center(board,Vector2i(1,0)).is_equal_approx(Vector3(1.732051,0,0)))
	assert(Grid.center(board,Vector2i(1,1)).is_equal_approx(Vector3(2.598076,0,1.5)))
	assert(is_equal_approx(Grid.center(board,Vector2i(3,3)).y,Grid.STEP*2.0))
	assert(Grid.pick(board,tiles,Vector3(-0.82,5,-0.9),Vector3.DOWN) == Grid.NONE)
	assert(Grid.pick(board,tiles,Vector3(-0.82,5,0.4),Vector3.DOWN) == Vector2i.ZERO)
	assert(Grid.pick(board,tiles,Grid.center(board,Vector2i(3,0))+Vector3.UP,Vector3.DOWN) == Grid.NONE)
	var ray := Vector3(0,-1,-1).normalized()
	return Grid.pick(board,tiles,Grid.center(board,Vector2i(3,3))-ray*10,ray) == Vector2i(3,3)

func test_ranged_attack_path() -> bool:
	var field := Battle.Field.new()
	var state := battle()
	var archer := state.create(0,"earth_3",Vector2i(1,1))
	var piece := Battle.Field.Piece.new()
	piece.build(archer,"missing",Color.BLUE)
	field.pieces[archer.serial] = piece
	field.lens = Battle.Field.Lens.new()
	field.add_child(field.lens)
	field.lens.configure()
	var target := Vector2i(3,3)
	field.play(state,[{"type":"action","unit":archer.serial,"kind":"attack","target":target}],[])
	var start := Grid.center(state.board,archer.pos)+Vector3.UP*Grid.STEP*2
	var end := Grid.center(state.board,target)+Vector3.UP*Grid.STEP*2
	assert(field.shot_position(0).is_equal_approx(start))
	assert(field.shot_position(1).is_equal_approx(end))
	assert(field.shot_position(0.5).y > start.lerp(end,0.5).y)
	field.finish()
	assert(field.shot_origin == Grid.NONE)
	piece.free()
	field.free()
	return true

class BadgeField extends Battle.Field:
	var flags: Array[int] = []
	var glyphs: Array[String] = []

	func banner(_tip: Vector2, _height: float, side: int) -> void:
		flags.append(side)

	func role_glyph(_center: Vector2, role: String) -> void:
		glyphs.append(role)

	func diamond(_center: Vector2, _radius: float, _color: Color) -> void:
		pass

func test_master_flags_and_timeline_frames() -> bool:
	var s := battle()
	var field := BadgeField.new()
	var creature := s.create(1,"earth_1",Vector2i.ZERO)
	for tile: float in [24.0,48.0]:
		field.flags.clear()
		for u: Unit in s.units:
			field.draw_badges(u,Vector2.ZERO,Vector2.UP,tile)
		assert(field.flags==[0,1])
	for master: Unit in [s.units[0],s.units[1]]:
		assert(Battle.Hud.portrait_frame_width(master)==3)
	assert(Battle.Hud.portrait_frame_width(creature)==1)
	field.free()
	return true

func test_healer_glyph_at_both_zoom_levels() -> bool:
	var s := battle()
	var field := BadgeField.new()
	for id: String in ["earth_5","water_5","sky_5"]:
		var healer := s.create(0,id,Vector2i(0,0))
		for tile: float in [24.0,48.0]:
			field.glyphs.clear()
			field.draw_badges(healer,Vector2.ZERO,Vector2.UP,tile)
			assert(field.glyphs==["heal"])
	field.free()
	return true

func test_piece_normals_and_outline() -> bool:
	const Piece = Battle.Field.Piece
	const Style = Battle.Style
	var unit := battle().units[0]
	var front := ImageTexture.create_from_image(Image.create(8,8,false,Image.FORMAT_RGB8))
	front.take_over_path("res://test_front.png")
	var normal := ImageTexture.create_from_image(Image.create(8,8,false,Image.FORMAT_RGB8))
	normal.take_over_path("res://test_front_normal.png")
	var back := ImageTexture.create_from_image(Image.create(4,4,false,Image.FORMAT_RGB8))
	back.take_over_path("res://test_back.png")
	var wrong := ImageTexture.create_from_image(normal.get_image())
	wrong.take_over_path("res://test_back_normal.png")
	Style.textures["sprites/test_front"] = front
	Style.textures["sprites/test_back"] = back
	var piece := Piece.new()
	piece.build(unit,"test",Style.side(unit.side))
	for facing: int in 6:
		piece.face(facing,1)
		assert(piece.body.get_shader_parameter("mirrored")==piece.sprite.flip_h)
		assert(piece.body.get_shader_parameter("pose_normal")== (normal if piece.sprite.texture==front else null))
	piece.mark(unit,false,false,false,false,false,false,false)
	assert(piece.body.get_shader_parameter("outline")==Style.c("ink"))
	piece.mark(unit,false,false,true,false,false,false,false)
	assert(piece.body.get_shader_parameter("outline")==Style.c("gold"))
	assert(piece.xray.get_shader_parameter("outline")==Style.c("gold"))
	piece.mark(unit,false,false,false,false,true,false,false)
	assert(piece.body.get_shader_parameter("outline")==Style.side(unit.side))
	piece.mark(unit,false,false,false,false,false,true,false)
	assert(piece.body.get_shader_parameter("outline")==Style.side(unit.side))
	piece.ink_outline = false
	piece.mark(unit,false,false,true,false,false,false,false)
	assert(piece.body.get_shader_parameter("outline")==Style.c("gold"))
	piece.free()
	Style.textures.erase("sprites/test_front")
	Style.textures.erase("sprites/test_back")
	Style.textures.erase(normal.resource_path)
	Style.textures.erase(wrong.resource_path)
	return true

func test_sheet_lighting_and_feedback() -> bool:
	const Piece = Battle.Field.Piece
	const Style = Battle.Style
	var unit := battle().units[0]
	var atlas := Style.art("master_00_motion","sprites")
	var path := atlas.resource_path.get_basename()+"_normal.png"
	Style.textures[path] = atlas
	var piece := Piece.new()
	piece.build(unit,"master_00",Style.side(unit.side))
	for sign_x: int in [-1,1]:
		piece.face(3,sign_x)
		assert(piece.body.get_shader_parameter("pose_normal")==atlas)
		assert(piece.body.get_shader_parameter("mirrored")==piece.sprite.flip_h)
		assert(is_equal_approx(piece.sprite.basis.z.z,float(sign_x)))
	piece.struck = true
	piece.animate(0,Piece.IMPACT)
	assert(piece.body.get_shader_parameter("flash").x>0)
	piece.struck = false
	piece.healed = true
	piece.animate(0,Piece.IMPACT)
	assert(piece.body.get_shader_parameter("flash").y>0)
	piece.animate(0,1)
	assert(piece.body.get_shader_parameter("flash")==Vector3.ZERO)
	piece.free()
	Style.textures.erase(path)
	return true

func test_critical_hp_and_active_colors() -> bool:
	const Style = Battle.Style
	var field := Battle.Field.new()
	var gold := Style.c("gold")
	for key: String in ["accent","low","move","summon","zoc",Style.ELEMENTS[0]]:
		assert(Style.c(key)!=gold)
	for u: Unit in battle().units:
		u.hp = 4
		assert(field.danger_outline(u).a==0)
		u.hp = 3
		field.elapsed = 0
		var dim := field.danger_outline(u)
		assert(dim.a>0 and Color(dim,1)==Style.c("low"))
		assert(field.hp_segment(u,0)==Style.side(u.side))
		field.elapsed = PI/14
		assert(field.danger_outline(u).a>dim.a and field.hp_segment(u,0)==Style.side(u.side))
		field.losses[u.serial] = u.hp
		var predicted := field.hp_segment(u,0)
		assert(predicted!=gold and (predicted.b>predicted.r)==(u.side==0))
		var piece := Battle.Field.Piece.new()
		piece.build(u,"missing",Style.side(u.side))
		piece.mark(u,false,false,false,true,true,false,false)
		assert(piece.halo.visible and piece.halo.material_override.albedo_color!=gold)
		piece.mark(u,false,true,true,false,false,false,false)
		assert(piece.halo.visible and piece.halo.material_override.albedo_color==gold)
		assert(piece.arrow.material_override.albedo_color==gold)
		piece.free()
	field.free()
	return true

class MoteField extends Battle.Field:
	var motes: Array[Vector2] = []

	func diamond(c: Vector2, _radius: float, color: Color) -> void:
		assert(Color(color,1.0) == Style.c("gain") and color.a > 0)
		motes.append(c)

func test_heal_motes_rise_and_fade() -> bool:
	var field := MoteField.new()
	for t: float in [0.0,1.0]:
		field.progress = t
		field.draw_heal_motes(Vector2.ZERO,60)
		assert(field.motes.is_empty())
	field.progress = 0.4
	field.draw_heal_motes(Vector2.ZERO,60)
	var start := field.motes.duplicate()
	field.motes.clear()
	field.progress = 0.7
	field.draw_heal_motes(Vector2.ZERO,60)
	assert(start.size()==5 and field.motes.size()==start.size())
	for i: int in start.size():
		assert(field.motes[i].y < start[i].y and start[i].y < 0)
	field.free()
	return true

func feedback_ui(s: State, sounds: Array[String]) -> Battle:
	var ui := Battle.new()
	ui.add_child(ui.field)
	ui.add_child(ui.hud)
	ui.state = s
	ui.actor = s.units[0]
	ui.sound.connect(sounds.append)
	for u: Unit in s.units:
		var piece := Battle.Field.Piece.new()
		ui.field.add_child(piece)
		piece.build(u,"missing" if u.master() else u.id,Battle.Style.side(u.side))
		ui.field.pieces[u.serial] = piece
	return ui

func test_crystal_heal_feedback() -> bool:
	var sounds: Array[String] = []
	var s := battle()
	var ui := feedback_ui(s,sounds)
	var piece := ui.field.pieces[0]
	ui.actor.hp = 9
	var old := s.clone()
	var result := A.wait(s,0)
	assert(result.ok)
	ui.play_events(old,result.events)
	assert(sounds == ["spell_heal"] and piece.healed and not piece.struck)
	assert(ui.field.effects.size()==1 and ui.field.effects[0].text=="+1")
	assert(ui.field.effects[0].color == Battle.Style.c("gain"))
	piece.animate(0,Battle.Field.Piece.IMPACT)
	assert(piece.sprite.modulate.g > 1 and piece.sprite.modulate.a == 1)
	ui.field.finish()
	assert(not piece.healed and piece.sprite.modulate == Color.WHITE)
	ui.free()
	return true

func test_full_hp_no_feedback() -> bool:
	var sounds: Array[String] = []
	var s := battle()
	var ally := s.create(0,"earth_1",Vector2i.ONE)
	var ui := feedback_ui(s,sounds)
	var old := s.clone()
	var result := A.cast(s,0,"spell_renew")
	assert(result.ok)
	ui.play_events(old,result.events,[ally.pos])
	assert(sounds.is_empty() and ui.field.effects.is_empty())
	assert(ui.field.pulses.is_empty())
	assert(not ui.field.pieces[0].healed and not ui.field.pieces[ally.serial].healed)
	ui.free()
	return true

func test_group_heal_one_cue() -> bool:
	var sounds: Array[String] = []
	var s := battle()
	var full := s.create(0,"sky_1",Vector2i(0,2))
	var first := s.create(0,"earth_1",Vector2i.ONE)
	var second := s.create(0,"water_1",Vector2i.ZERO)
	first.hp = 8
	second.hp = 9
	var ui := feedback_ui(s,sounds)
	var old := s.clone()
	var result := A.cast(s,0,"spell_renew")
	assert(result.ok)
	ui.play_events(old,result.events,[full.pos,first.pos,second.pos])
	assert(sounds == ["spell_heal"] and ui.field.effects.size()==2)
	assert(ui.field.pulses == [first.pos,second.pos])
	assert(ui.field.pieces[first.serial].healed and ui.field.pieces[second.serial].healed)
	assert(not ui.field.pieces[full.serial].healed and not ui.field.pieces[0].healed)
	ui.free()
	return true

func test_instant_skill_heal_feedback() -> bool:
	var sounds: Array[String] = []
	var s := battle()
	var healer := s.create(0,"sky_5",Vector2i.ONE)
	healer.hp = 9
	activate(s,healer)
	var ui := feedback_ui(s,sounds)
	ui.actor = healer
	ui.field.instant = true
	var old := s.clone()
	var result := A.cast(s,healer.serial,healer.skills[0],healer.pos)
	assert(result.ok)
	ui.play_events(old,result.events,[healer.pos])
	var piece := ui.field.pieces[healer.serial]
	assert(sounds == ["spell_heal"] and piece.casting and not piece.healed)
	assert(ui.field.pulses.is_empty())
	assert(ui.field.effects[0].text == "+1")
	ui.free()
	return true

func test_billboard_facing() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var expected := [Vector2i(0,1),Vector2i(1,1),Vector2i(1,0),Vector2i.ZERO,Vector2i.ZERO,Vector2i(0,1)]
	for i: int in 6:
		assert(Piece.pose(i,1) == expected[i])
		assert(Piece.pose(i,-1) == expected[(i+3)%6])
	return true

func test_skirmish_maps() -> bool:
	for i: int in Battle.MAPS.size():
		var board := Board.new()
		board.read(Battle.Style.Pack.resolve("maps/%s.json" % Battle.MAPS[i]))
		var legacy: bool = Battle.MAPS.size() == 3
		if legacy:
			assert(board.size == Vector2i(12+4*i,10+2*i))
		else:
			assert(Battle.MAPS.size() == (2 if Battle.Style.Pack.id=="demo" else 4) and board.size.x <= 32 and board.size.y <= 32)
		var count: int = 0
		var tiles := Grid.cells(board)
		for p: Vector2i in tiles:
			if board.crystal(p):
				count += 1
				assert(board.owners.has(p))
			if board.tile(p) != 11 and Grid.pick(board,tiles,Grid.center(board,p)+Vector3.UP*10,Vector3.DOWN) != p:
				print(Battle.MAPS[i],p)
				return false
		assert(count == board.owners.size())
		if Battle.Style.Pack.id=="demo":
			assert(count == {"ford":8,"gorge":14}[Battle.MAPS[i]])

		var s := State.new()
		assert(s.setup(board,1,[{"id":"class_04"},{"id":"class_24"}]))
		for u: Unit in s.units:
			assert((not legacy or board.crystal(u.pos)) and M.routes(s,u).stops.size() > 1)
	return true

func test_hud_queries() -> bool:
	var s: State = battle()
	var u: Unit = s.create(0,"earth_1",Vector2i.ZERO)
	var dead: Unit = s.create(1,"fire_1",Vector2i(1,0))
	dead.change_hp(-10,[])
	u.wait = 1
	s.units[0].remaining = 2
	s.units[1].wait = 2
	s.mp[0] = 0
	var before: Array = snapshot(s)
	assert(T.upcoming(s) == [u,s.units[0],s.units[1]])
	var flow: Dictionary = T.economy(s,0)
	assert(flow.upkeep == u.upkeep() and T.economy(s,1).upkeep == 0)
	assert(snapshot(s) == before)
	T.settle(s,0,[])
	assert(s.mp[0] == flow.income-flow.upkeep)
	s.winner = 1
	return T.upcoming(s).is_empty()

func test_draft_and_cancel() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var before: Array = snapshot(ui.state)
	var dest: Vector2i = Grid.NONE
	for cell: Vector2i in ui.commands:
		if cell == ui.actor.pos:
			continue
		for cmd: Dictionary in ui.commands[cell]:
			if cmd.kind == "summon" and cmd.id == "earth_1":
				dest = cell
				break
		if dest != Grid.NONE:
			break
	assert(dest != Grid.NONE)
	ui.select_cell(dest)
	assert(ui.field.active.pos == dest and ui.actor.pos != dest)
	ui.change(Battle.Phase.SUMMON)
	ui.choose("summon","earth_1")
	assert(ui.phase == Battle.Phase.TARGET)
	var p: Vector2i = ui.options.keys()[0]
	ui.select_cell(p)
	assert(ui.phase == Battle.Phase.FACE and ui.field.area.has(p))
	ui.back()
	assert(ui.phase == Battle.Phase.TARGET)
	ui.back()
	ui.back()
	ui.change(Battle.Phase.SPELL)
	ui.choose("cast","spell_rise")
	assert(ui.phase == Battle.Phase.FACE)
	for tile: Vector2i in ui.field.tiles:
		assert(ui.field.area.has(tile) == (ui.state.board.tile(tile) in [6,7,8]))
	ui.back()
	assert(ui.phase == Battle.Phase.SPELL)
	ui.back()
	ui.back()
	var ok: bool = ui.phase == Battle.Phase.MOVE and snapshot(ui.state) == before
	ui.free()
	return ok

func test_crystal_palette() -> bool:
	const Terrain = preload("../game/battle/terrain.gd")
	var theme: Dictionary = Terrain.Style.config
	var gradients: Array[PackedColorArray] = []
	for side: int in [-1,0,1]:
		var key: String = {-1:"neutral",0:"a",1:"b"}[side]
		var ends: Array = theme.crystals[key]
		var palette := Terrain.crystal_palette(side)
		assert(palette == PackedColorArray([Color(ends[0]),Color(theme.colors[key]),Color(ends[1])]))
		assert(palette[0].get_luminance() < palette[2].get_luminance())
		assert(not gradients.has(palette))
		gradients.append(palette)
	return true

func test_crystal_footprint() -> bool:
	const Terrain = preload("../game/battle/terrain.gd")
	var board: Board = battle().board
	var land := Terrain.new()
	land.build(board,Grid.cells(board))
	for p: Vector2i in Grid.cells(board):
		assert(land.gems.has(p)==board.crystal(p))
		if not board.crystal(p):
			continue
		assert(not land.groups.has(board.tile(p)))
		var gem: MeshInstance3D = land.gems[p]
		assert(gem.mesh==land.column and gem.mesh.get_surface_count()==2)
		assert(gem.transform.is_equal_approx(Terrain.column_transform(Grid.center(board,p))))
		for surface: int in 2:
			assert(gem.get_active_material(surface)==gem.material_override)
	land.free()
	return true

func test_crystal_capture() -> bool:
	const Terrain = preload("../game/battle/terrain.gd")
	var board: Board = battle().board
	var p := Vector2i(3,1)
	board.owners.erase(p)
	var land := Terrain.new()
	land.build(board,Grid.cells(board))
	var mat: ShaderMaterial = land.gems[p].material_override
	assert(not mat.get_shader_parameter("owned") and mat.get_shader_parameter("capture")==1.0)
	board.owners[p] = 0
	land.sync(board)
	assert(mat.get_shader_parameter("owned") and mat.get_shader_parameter("capture")==0.0)
	assert(mat.get_shader_parameter("old_side_color")==Terrain.GEMS[-1])
	land._process(0.25)
	land.sync(board)
	assert(mat.get_shader_parameter("capture")==0.5)
	land._process(0.25)
	assert(mat.get_shader_parameter("capture")==1.0 and land.sweeps.is_empty())
	board.owners[p] = 1
	land.sync(board)
	assert(mat.get_shader_parameter("old_side_color")==Terrain.GEMS[0])
	land.instant = true
	assert(not mat.get_shader_parameter("animate") and mat.get_shader_parameter("capture")==1.0)
	board.owners[p] = 0
	land.sync(board)
	assert(mat.get_shader_parameter("capture")==1.0 and mat.get_shader_parameter("side_color")==Terrain.GEMS[0])
	land.instant = false
	assert(mat.get_shader_parameter("animate") and land.sweeps.is_empty())
	land.free()
	return true

func test_terrain_sync() -> bool:
	const Terrain = preload("../game/battle/terrain.gd")
	var board: Board = battle().board
	var land := Terrain.new()
	land.build(board,Grid.cells(board))
	var count: int = 0
	for batch: MultiMeshInstance3D in land.batches.values():
		count += batch.multimesh.instance_count
	assert(count+land.gems.size() == 23 and not land.batches.has(11))
	var shallow: MultiMesh = land.batches[7].multimesh
	var deep: Vector2i = land.groups[9][0]
	var old: Material = shallow.mesh.surface_get_material(0)
	board.tide(1)
	var crystal := Vector2i(3,1)
	board.owners[crystal] = 1
	land.sync(board)
	assert(shallow.mesh.surface_get_material(0) != old)
	assert(is_equal_approx(Terrain.column_transform(Grid.center(board,land.groups[7][0])).origin.y,Grid.STEP))
	assert(Terrain.column_transform(Grid.center(board,deep)).origin.y == 0)
	assert(land.gems[crystal].material_override.get_shader_parameter("side_color") == Terrain.GEMS[1])
	board.tide(-1)
	land.sync(board)
	assert(is_equal_approx(Terrain.column_transform(Grid.center(board,land.groups[7][0])).origin.y,-Grid.STEP))
	board.offset = 0
	land.sync(board)
	var restored: bool = shallow.mesh.surface_get_material(0) == old
	land.free()
	return restored

func test_piece_motion() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var piece := Piece.new()
	piece.build(battle().units[0],"missing",Color.BLUE)
	piece.face(1,1)
	assert(piece.sprite.flip_h and piece.sprite.texture == piece.poses[1])
	piece.recoil = Vector3.RIGHT
	piece.struck = true
	piece.fallen = true
	piece.animate(0,0.32)
	assert(piece.sprite.position.x > 0.5 and piece.sprite.modulate.r > 1)
	assert(piece.sprite.modulate.a == 1 and piece.shadow.position.x == piece.sprite.position.x)
	piece.animate(0,0.7)
	assert(piece.sprite.rotation.z < 0 and piece.sprite.modulate.a < 1)
	piece.animate(0,1)
	assert(piece.sprite.modulate.a == 0 and piece.xray.get_shader_parameter("opacity") == 0)
	piece.fallen = false
	piece.summoned = true
	piece.animate(0,0)
	assert(piece.sprite.position.y < 0)
	piece.animate(0,1)
	var ok: bool = piece.sprite.position.y > 0
	piece.free()
	return ok

func test_grounded_stride_and_cast_without_sheet() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var piece := Piece.new()
	piece.build(battle().units[0],"hero_female_class_missing",Color.BLUE)
	assert(not piece.sheet and piece.poses.size()==2)
	piece.face(3,1)
	piece.animate(0,1)
	var feet := piece.sprite.position
	var idle: Vector4 = piece.body.get_shader_parameter("joints")
	piece.animate(0.5,1)
	assert(piece.sprite.position == feet and piece.body.get_shader_parameter("joints") != idle)
	piece.step(0.25)
	var first: Vector4 = piece.body.get_shader_parameter("joints")
	piece.step(0.75)
	var second: Vector4 = piece.body.get_shader_parameter("joints")
	assert(first.y * second.y < 0 and piece.sprite.position == feet)
	assert(piece.xray.get_shader_parameter("joints") == second)
	piece.step(1)
	piece.casting = true
	piece.animate(0,Piece.IMPACT)
	var cast: Vector4 = piece.body.get_shader_parameter("joints")
	assert(cast.w < -0.3 and piece.sprite.position.y > feet.y and piece.shadow.scale.x < 1)
	piece.animate(0,1)
	assert(piece.sprite.position == feet and piece.shadow.scale == Vector3.ONE)
	piece.free()
	return true

func test_flight_swim_and_ranged_attack_without_sheet() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var state := battle()
	var bird := Piece.new()
	bird.build(state.create(0,"sky_1",Vector2i.ZERO),"missing",Color.BLUE)
	bird.face(0,1)
	bird.step(0.25)
	var wings: Vector4 = bird.body.get_shader_parameter("joints")
	bird.step(0.75)
	var down: Vector4 = bird.body.get_shader_parameter("joints")
	assert(wings.z > down.z and wings.y == 0)
	bird.free()
	var swimmer := Piece.new()
	swimmer.build(state.create(1,"water_3",Vector2i(1,0)),"missing",Color.RED)
	swimmer.face(3,1)
	swimmer.step(0.25)
	var stroke: Vector4 = swimmer.body.get_shader_parameter("joints")
	assert(stroke.x > 0 and stroke.y == 0)
	swimmer.step(1)
	swimmer.recoil = Vector3.RIGHT
	swimmer.animate(0,Piece.IMPACT)
	assert(swimmer.sprite.position.x < 0)
	swimmer.animate(0,1)
	assert(swimmer.sprite.position.x == 0)
	swimmer.free()
	return true

func check_motion_sheet(unit: Unit, id: String) -> void:
	const Piece = preload("../game/battle/piece.gd")
	var piece := Piece.new()
	piece.build(unit,id,Color.BLUE)
	assert(is_equal_approx(piece.sprite.pixel_size,Piece.PIXEL))
	assert(piece.sheet and piece.sheet.regions.size()==96,id)
	assert(piece.sprite.texture.resource_path.get_file()==id+"_motion.png",id)
	for facing: int in [3,1]:
		piece.face(facing,1)
		for frame: int in 48:
			piece.show_frame(frame)
			var index := frame+(48 if facing==1 else 0)
			var cell := Rect2i(index%8*96,index/8*96,96,96)
			assert(cell.encloses(Rect2i(piece.sprite.region_rect)),id)
			var rect := piece.sprite.region_rect
			for material: ShaderMaterial in [piece.body,piece.xray]:
				assert(material.get_shader_parameter("frame_bounds")==Vector4(rect.position.x,rect.position.y,rect.end.x,rect.end.y),id)
				assert(material.get_shader_parameter("mirrored")==piece.sprite.flip_h,id)
			assert(piece.mask.get_true_bit_count()>0 and piece.pixel_rect().size==piece.sprite.region_rect.size,id)
	var second := Piece.new()
	second.build(unit,id,Color.BLUE)
	assert(piece.sheet==second.sheet and second.frame_index==0)
	second.free()
	piece.free()

func test_creature_motion_sheets() -> bool:
	var ids: Array = []
	for master: Dictionary in Battle.Campaign.masters.values():
		if master.id in Battle.Style.Pack.manifest.get("skirmish_masters",Battle.Campaign.masters.keys()):
			for id: String in master.creatures:
				if id not in ids:
					ids.append(id)
	assert(ids.size()==(6 if Battle.Style.Pack.id=="demo" else 24))
	for id: String in ids:
		check_motion_sheet(battle().create(0,id,Vector2i.ZERO),id)
	return true

func test_master_motion_sheets() -> bool:
	var unit := battle().units[0]
	for id: String in Battle.Style.Pack.manifest.get("skirmish_masters",Battle.Campaign.masters.keys()):
		var master: Dictionary = Battle.Campaign.masters[id]
		unit.id = master.class_id
		check_motion_sheet(unit,master.id)
	var variants: Array = Battle.Style.Pack.dictionary("protagonist.json").variants
	for variant: Dictionary in variants:
		unit.id = variant.class_id
		check_motion_sheet(unit,Battle.Style.hero_id(variant.gender,unit.id))
	return true

func test_creature_motion_timing() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var piece := Piece.new()
	piece.build(battle().create(0,"earth_1",Vector2i.ZERO),"earth_1",Color.BLUE)
	assert(piece.sheet and piece.sprite.region_enabled)
	piece.face(3,1)
	piece.elapsed = 0
	for i: int in 8:
		piece.animate(0,1)
		assert(piece.frame_index==i)
		piece.elapsed += 0.125
		piece.step((i+0.5)/8)
		assert(piece.frame_index==8+i)
		piece.step(1)
	piece.recoil = Vector3.RIGHT
	for i: int in 12:
		piece.animate(0,(i+0.5)/12)
		assert(piece.frame_index==16+i)
	piece.animate(0,Piece.IMPACT)
	assert(piece.frame_index==20 and piece.sprite.position.z>0)
	var region := piece.sprite.region_rect
	var box := piece.pixel_rect()
	piece.face(0,1)
	assert(piece.sprite.flip_h and piece.sprite.region_rect==region)
	assert(piece.pixel_rect().position.x==-box.end.x)
	piece.face(1,1)
	assert(piece.frame_index==68 and piece.sprite.region_rect!=region)
	piece.face(1,-1)
	assert(piece.frame_index==20 and not piece.sprite.flip_h)
	piece.recoil = Vector3.ZERO
	piece.casting = true
	piece.animate(0,Piece.IMPACT)
	assert(piece.frame_index==30 and piece.sprite.position.z<0)
	piece.casting = false
	piece.summoned = true
	piece.animate(0,0)
	assert(piece.frame_index==28 and piece.sprite.position.y<0 and piece.sprite.position.z==0)
	piece.summoned = false
	piece.struck = true
	piece.animate(0,Piece.IMPACT-0.01)
	assert(piece.frame_index<8)
	piece.animate(0,Piece.IMPACT)
	assert(piece.frame_index==36 and piece.sprite.modulate.r>1)
	piece.animate(0,0.75)
	assert(piece.frame_index==39)
	piece.fallen = true
	piece.animate(0,Piece.IMPACT)
	assert(piece.frame_index==40)
	piece.animate(0,1)
	assert(piece.frame_index==47 and piece.sprite.modulate.a==0)
	piece.free()
	return true

func test_light_and_camera() -> bool:
	const Lens = preload("../game/battle/lens.gd")
	var world := Node3D.new()
	var lens := Lens.new()
	world.add_child(lens)
	lens.configure()
	var s := battle()
	s.fixed_period = 1
	s.clock = 1320
	lens.light(s)
	var day: Color = lens.sun.light_color
	s.fixed_period = -1
	lens.light(s)
	assert(lens.sun.light_color != day)
	s.clock = 360
	lens.light(s)
	assert(lens.sun.rotation_degrees.x > -30)
	assert(lens.environment.ssao_enabled == lens.desktop and lens.environment.glow_enabled)
	lens.fit(Vector2i(20,14),Vector2(942,556))
	var start: Vector3 = lens.target
	lens.pan(Vector2(80,0))
	assert(lens.target.x > start.x)
	lens.sign_x = -1
	lens.pan(Vector2(80,0))
	var ok: bool = lens.target.is_equal_approx(start)
	world.free()
	return ok

func test_camera_top_buffer() -> bool:
	const Piece = Battle.Field.Piece
	var lens := Battle.Field.Lens.new()
	lens.fov = 24
	var view := Vector2(1280,720)
	lens.safe = Rect2(8,70,1000,570)
	# The runner executes before cameras enter the tree. Project the top of
	# a 44-pixel hero with the same vertical FOV as the battle viewport.
	var projection := Projection.create_perspective(lens.fov,view.aspect(),lens.near,lens.far)
	for direction: int in [1,-1]:
		lens.sign_x = direction
		lens.fit(Vector2i(32,32),view)
		lens.pan(Vector2(0,-5000))
		var foot := Vector3(lens.extent.x/2,0,0 if direction==1 else lens.extent.z)
		var head := foot+Vector3.UP*44*Piece.PIXEL*Piece.upright()
		var local := lens.transform.inverse()*head
		var clip := projection*Vector4(local.x,local.y,local.z,1)
		var screen_y := (1.0-clip.y/clip.w)*view.y*0.5
		assert(screen_y>lens.safe.position.y)
		var limit := lens.target
		lens.pan(Vector2(0,-5000))
		assert(limit.is_equal_approx(lens.target))
	lens.sun.free()
	lens.free()
	return true

func test_large_camera() -> bool:
	const Lens = preload("../game/battle/lens.gd")
	var lens := Lens.new()
	lens.fov = 24
	lens.fit(Vector2i(32,32),Vector2(942,556))
	assert(lens.distance < lens.fitted)
	lens.jump(Vector2(-20,500))
	var edge := lens.target
	assert(edge.x>0 and edge.x<lens.extent.x/2)
	assert(edge.z>lens.extent.z/2 and edge.z<lens.extent.z)
	lens.pan(Vector2(-5000,5000))
	assert(lens.target.is_equal_approx(edge))
	lens.sign_x = -1
	lens.update_pose()
	assert(lens.target.z<edge.z)
	lens.fit(Vector2i(32,32),Vector2(1280,720))
	lens.jump(Vector2.ZERO)
	var full := lens.target
	lens.safe = Rect2(8,70,1000,570)
	lens.jump(Vector2.ZERO)
	assert(lens.target.x<full.x and lens.target.z<full.z)
	lens.fit(Vector2i(8,32),Vector2(1280,720))
	lens.jump(Vector2.ZERO)
	assert(is_equal_approx(lens.target.x,lens.extent.x/2) and lens.target.z<lens.extent.z/2)
	lens.safe = Rect2()
	lens.fit(Vector2i(24,32),Vector2(942,556),true)
	lens.jump(Vector2.ZERO)
	assert(lens.target.is_equal_approx(lens.extent*0.5))
	var ok: bool = lens.distance == lens.fitted
	lens.sun.free()
	lens.free()
	return ok

func test_dismiss_menu() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	var p: Vector2i = ui.commands.keys()[1]
	var ally := ui.state.create(0,"earth_1",p)
	ui.change(Battle.Phase.DISMISS)
	ui.back()
	assert(ally.alive() and ui.phase == Battle.Phase.MOVE)
	ui.change(Battle.Phase.DISMISS)
	ui.select_cell(p)
	assert(ally.alive() and ui.dismiss_id==ally.serial)
	ui.back()
	assert(ally.alive() and ui.dismiss_id==-1)
	ui.select_cell(p)
	ui.confirm_dismiss()
	var ok: bool = not ally.alive() and ui.actor.serial == 0 and ui.commands.has(p)
	ui.free()
	return ok

func test_range_labels() -> bool:
	const Style = preload("../game/battle/skin.gd")
	assert(Style.trajectory(B.basics[1],"zh")=="近接（相鄰 1 格）")
	assert(Style.trajectory(B.basics[1],"en")=="Melee (adjacent)")
	assert(Style.trajectory(B.basics[5],"zh")=="拋射・中弧　射程 5 格")
	assert(Style.trajectory(B.basics[5],"en")=="Arc (medium), range 5")
	assert(Style.trajectory({"mode":2,"range":6},"en")=="Line, range 6")
	assert(Style.trajectory(B.spells.spell_burst,"en")=="Unblocked, range 3")
	assert(Style.trajectory({"mode":4},"zh")=="自身")
	return Style.trajectory(B.spells.spell_rise,"zh")=="全場"

func test_class_radar() -> bool:
	const Menu = preload("../game/menu.gd")
	var jobs := Menu.selectable_jobs(Battle.Style.Pack.dictionary("protagonist.json"))
	for axis: int in 6:
		var values: Array[int] = []
		for id: String in jobs:
			values.append(B.classes[id].adjustments[B.tuning.adjustment][Menu.STAT_KEYS[axis]])
		for i: int in jobs.size():
			var ratio := Menu.stat_preview(jobs[i],jobs)[axis]
			var expected := 0.5 if values.max()==values.min() else inverse_lerp(values.min(),values.max(),values[i])
			assert(is_equal_approx(ratio,expected))
	return true

func test_affinity_forecast() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer := ui.state.create(0,"earth_3",Vector2i(11,5))
	var positions := [Vector2i(9,4),Vector2i(13,4),Vector2i(10,7),Vector2i(13,7)]
	var ids := ["water_1","fire_1","sky_1","earth_1"]
	var keys := ["strong","neutral","weak","resisted"]
	for i: int in ids.size():
		ui.state.create(1,ids[i],positions[i])
	activate(ui.state,archer)
	ui.begin()
	ui.select_cell(archer.pos)
	ui.choose("attack","")
	assert(ui.phase==Battle.Phase.TARGET)
	for i: int in ids.size():
		ui.highlight_area(positions[i])
		assert(ui.forecast.size()==1 and ui.forecast[0].affinity==keys[i])
		assert(ui.favorable==(i==0))
	assert(ui.hud.matchup(1)=="剋：水　被剋：天")
	ui.back()
	ui.back()
	var master: Unit = ui.state.units[0]
	activate(ui.state,master)
	ui.state.mp[0] = master.stat("max_mp")
	ui.begin()
	ui.select_cell(master.pos)
	ui.change(Battle.Phase.SPELL)
	ui.choose("cast","spell_burst")
	assert(ui.phase==Battle.Phase.TARGET)
	ui.highlight_area(positions[0])
	assert(ui.forecast.size()==1 and ui.forecast[0].affinity=="neutral")
	ui.free()
	return true

func test_control_tooltips_and_ranges() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var hud := ui.hud
	for lang: String in ["zh","en"]:
		ui.lang = lang
		for enlarged: bool in [false,true]:
			hud.expanded = enlarged
			assert(hud.map_size_action()==("shrink" if enlarged else "expand"))
			assert(hud.keycap(hud.map_size_action())=="M")
		assert(hud.target_range({})==ui.term("adjacent"))
		assert(hud.target_range({"mode":0,"range":2,"radius":0})==ui.term("reach")%2)
		assert(hud.target_range({"mode":2,"range":6,"radius":0})==("直線　射程 6 格" if lang=="zh" else "Line, range 6"))
		assert(hud.target_range({"mode":4,"radius":2}).ends_with(ui.term("radius")%2))
		hud.zones.clear()
		var area := Rect2(0,0,100,30)
		hud.zone(area,Callable(),ui.term("rotate_tip"),"",null,hud.keycap("rotate"))
		assert(hud.get_tooltip(area.get_center())==ui.term("rotate_tip")+"\n[ R ]")
		hud.zone(area,Callable(),ui.term("close"))
		assert(hud.get_tooltip(area.get_center())==ui.term("close"))
		assert(hud.get_tooltip(Vector2(200,200))=="")
		assert(hud.time_str(780)=="13:00" and hud.time_str(1440)=="00:00")
		assert(ui.term("wait_time")%100==("100 分後" if lang=="zh" else "In 100 min"))
	ui.free()
	return true

func test_forecast_after_moving_uphill() -> bool:
	var ui: Battle = Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer: Unit = ui.state.create(0,"earth_3",Vector2i(11,6))
	var dest: Vector2i = Vector2i(11,5)
	var victim: Unit = ui.state.create(1,"fire_1",Vector2i(9,6))
	victim.facing = H.direction(victim.pos,dest)
	activate(ui.state,archer)
	ui.begin()
	ui.select_cell(dest)
	ui.choose("attack","")
	ui.highlight_area(victim.pos)
	var predicted: int = -ui.forecast[0].delta
	var before: int = victim.hp
	var result: Dictionary = A.apply(ui.state,ui.options[victim.pos])
	var ok: bool = result.ok and predicted == 4 and before - victim.hp == predicted
	ui.free()
	return ok

func test_forecast_attack_angles() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.choose_map(1)
	var archer := ui.state.create(0,"earth_3",Vector2i(11,5))
	var target := Vector2i(9,4)
	ui.state.create(1,"water_1",target)
	activate(ui.state,archer)
	ui.begin()
	ui.select_cell(archer.pos)
	ui.choose("attack","")
	var direction := H.direction(target,archer.pos)
	var victim := ui.draft.at(target)
	for lang: String in ["zh","en"]:
		ui.lang = lang
		for i: int in 6:
			victim.facing = (direction+i)%6
			ui.highlight_area(target)
			var expected: String = ui.word("attack_angles",[0,1,2,3,2,1][i])+" +%d"%[4,5,7,8,7,5][i]
			assert(expected in ui.hud.modifiers(ui.forecast[0],false))
			assert(ui.hud.modifiers(ui.forecast[0],true)[-1]==ui.term("terrain_rate")%B.terrain[ui.draft.board.tile(target)].damage_pct)
	ui.free()
	return true

func test_window_points() -> bool:
	const Main = preload("../game/main.gd")
	assert(Main.point_scale(Vector2i(2560,1440),1.0)==1.0)
	assert(Main.point_scale(Vector2i(3024,1964),2.0)==2.0)
	assert(Main.point_scale(Vector2i(960,540),1.0)==0.75)
	var ui := Main.new()
	ui.add_child(ui.menu)
	for dim: Vector2 in [Vector2(1280,720),Vector2(1920,1080),Vector2(2560,1440),Vector2(1600,1200)]:
		ui.size = dim
		for compact: bool in [false,true]:
			ui.prefs.compact = compact
			ui.layout()
			assert(ui.menu.size==Vector2(Main.BASE))
			assert(ui.menu.scale==Vector2.ONE*(0.85 if compact else 1.0))
			assert(ui.menu.position*2+ui.menu.size*ui.menu.scale==dim)
	ui.free()
	return true

func test_field_resize() -> bool:
	const Lens = preload("../game/battle/lens.gd")
	var lens := Lens.new()
	lens.fov = 24
	for dim: Vector2 in [Vector2(1280,720),Vector2(1920,1080),Vector2(2560,1440),Vector2(1600,1200)]:
		for factor: float in [1.0,0.85]:
			lens.safe = Rect2(Vector2(8,70)*factor,dim-Vector2(280,150)*factor)
			lens.fit(Vector2i(32,32),dim)
			assert(is_equal_approx(lens.distance/dim.y,40.0/720.0))
			lens.fit(Vector2i(32,32),dim,true)
			assert(lens.distance==lens.fitted)
	lens.sun.free()
	lens.free()
	return true

func test_description_wrap() -> bool:
	const Menu = preload("../game/menu.gd")
	var menu := Menu.new()
	var font := Menu.Style.font("body")
	for id: String in menu.jobs:
		for lang: String in ["zh","en"]:
			var description: String = menu.classes[id].description[lang]
			var bounds := font.get_multiline_string_size(description,HORIZONTAL_ALIGNMENT_LEFT,245,14,-1,Menu.WRAP)
			assert(bounds.x<=246 and bounds.y>font.get_height(14) and bounds.y<123)
	menu.free()
	return true

func test_summon_marks() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	ui.select_cell(ui.actor.pos)
	var f := ui.field
	var cells: Array[Vector2i] = []
	for i: int in 6:
		var p := Battle.Hex.neighbor(f.destination,i)
		if f.state.board.contains(p):
			cells.append(p)
	ui.commands[f.destination] = [
		{"kind":"summon","id":"earth_1","target":cells[0]},
		{"kind":"summon","id":"fire_1","target":cells[1]},
	]
	ui.change(Battle.Phase.SUMMON)
	assert(f.summoning and f.stops.size()==2 and f.invalid.has(cells[2]))
	f.instant = true
	f.elapsed = 0.45
	assert(f.summon_color(cells[0])==Color(Battle.Style.c("summon"),0.22))
	assert(f.summon_color(cells[2])==Color(Battle.Style.c("b"),0.8))
	f.instant = false
	assert(f.summon_color(cells[0]).a>0.22)
	f.instant = true
	f.dirty = false
	ui.hud.set_preview("summon","earth_1")
	assert(f.stops.has(cells[0]) and f.invalid.has(cells[1]))
	assert(f.dirty)
	ui.hud.leave()
	assert(f.stops.size()==2)
	ui.hud.filter_list(Battle.Style.ELEMENTS.find("earth"))
	assert(f.stops.size()==1 and f.stops.has(cells[0]))
	ui.choose("summon","earth_1")
	assert(f.summoning and f.stops==ui.options and f.invalid.has(cells[1]))
	ui.back()
	ui.back()
	assert(not f.summoning and f.invalid.is_empty())
	ui.free()
	return true

func test_summon_order() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	ui.begin()
	ui.select_cell(ui.actor.pos)
	ui.change(Battle.Phase.SUMMON)
	var hud := ui.hud
	assert(hud.summon_list.size()==24)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = Vector2(20,hud.size.y-539+(hud.VISIBLE_ROWS-1)*hud.ROW_HEIGHT+10)
	hud.zone(Rect2(wheel.position,Vector2(10,10)),Callable(),"","summon")
	for tab: int in Battle.Style.ELEMENTS.size():
		hud.filter_list(tab)
		var ids := hud.summon_list
		assert(ui.scroll==0 and ids.size()==(24 if tab==0 else 6))
		for i: int in ids.size():
			assert(tab==0 or B.creatures[ids[i]].element==Battle.Style.ELEMENTS[tab])
			if i>0:
				var prev: int = B.creatures[ids[i-1]].summon_mp
				var cost: int = B.creatures[ids[i]].summon_mp
				assert(prev<cost or (prev==cost and ids[i-1]<ids[i]))
			hud._gui_input(wheel)
		assert(ui.scroll==ids.size()-hud.VISIBLE_ROWS and hud.preview_id==ids.back())
	ui.free()
	return true

func test_summon_name_and_element_labels() -> bool:
	var ui := Battle.new()
	ui._ready()
	var font := Battle.Style.font("body")
	for lang: String in ["zh","en"]:
		ui.lang = lang
		for creature: Dictionary in ui.names.values():
			assert(font.get_string_size(creature.name[lang],HORIZONTAL_ALIGNMENT_LEFT,-1,11).x<=124)
		for element: int in range(1,Battle.Style.ELEMENTS.size()):
			assert(font.get_string_size(ui.word("elements",element),HORIZONTAL_ALIGNMENT_LEFT,-1,11).x<=39)
			assert(font.get_string_size(ui.hud.matchup(element),HORIZONTAL_ALIGNMENT_LEFT,-1,11).x<=167)
	ui.free()
	return true

func test_column_labels_and_modifiers() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var hud := ui.hud
	for lang: String in ["zh","en"]:
		ui.lang = lang
		assert(ui.term("hourly_net")%17==("+17/小時" if lang=="zh" else "+17/h"))
		assert(ui.term("hourly_net")%(-4)==("-4/小時" if lang=="zh" else "-4/h"))
		var hit := {"affinity":"neutral","terrain":100,"angle":0,"bonus":0}
		assert(hud.modifiers(hit,false).is_empty())
		assert(hud.modifiers(hit,true).size()==3)
		hit.terrain = 80
		assert(hud.modifiers(hit,false)==PackedStringArray([ui.term("terrain_rate")%80]))
		hit.affinity = "weak"
		assert(hud.modifiers(hit,false)[0]==ui.term("weak").strip_edges())
		for i: int in Battle.Style.MOVES.size():
			var label := ui.word("movement",i)
			assert(Battle.Style.font("body").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x<=72)
		for i: int in 10:
			var label := ui.word("layers",i)
			assert(Battle.Style.font("body").get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x<=108)
	ui.free()
	return true

func test_poison_forecast() -> bool:
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	ui._ready()
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i(2,1))
	var enemy := s.create(1,"sky_1",Vector2i.ONE)
	activate(s,u)
	ui.resume_data = Battle.Snapshot.encode(s)
	assert(ui.setup())
	ui.begin()
	ui.select_cell(u.pos)
	ui.highlight_area(enemy.pos)
	assert(ui.forecast.size()==2 and ui.forecast[1].unit==u.serial)
	assert(ui.hud.modifiers(ui.forecast[1],false).is_empty())
	assert(ui.field.losses[u.serial]==-B.tuning.poison_hp and not ui.field.friendly.has(u.pos))
	ui.action(4)
	assert(ui.field.losses[u.serial]==-B.tuning.poison_hp and ui.actor.hp==10)
	ui.free()
	return true

func test_status_materials_and_recovery() -> bool:
	const Piece = Battle.Field.Piece
	var unit := battle().create(0,"sky_1",Vector2i.ZERO)
	for id: String in ["sky_1","static_test","missing"]:
		if id=="static_test":
			for suffix: String in ["_front","_back"]:
				Battle.Style.textures["sprites/"+id+suffix] = Battle.Style.art("sky_1"+suffix,"sprites")
		var piece := Piece.new()
		piece.build(unit,id,Color.BLUE)
		piece.face(1,1)
		piece.faded = true
		piece.elapsed = 0.125
		piece.animate(0,1)
		var idle_joints: Variant = piece.body.get_shader_parameter("joints")
		var mask := piece.mask
		var cover := piece.cover_mask()
		for effect: int in [1,2,4]:
			unit.flags = Unit.CREATURE | effect
			unit.remaining = 4
			piece.mark(unit,false,false,false,false,true,false,false)
			piece.animate(0.25,1)
			assert(piece.body.get_shader_parameter("status")==effect)
			assert(piece.body.get_shader_parameter("material_color")==Battle.Style.c(Battle.Style.STATUS[effect]))
			assert(piece.body.get_shader_parameter("tint")==Color.WHITE)
			assert(piece.body.next_pass==piece.xray and is_equal_approx(piece.body.get_shader_parameter("opacity"),0.45))
			assert(piece.mask==mask and piece.cover_mask()==cover)
			if piece.sheet:
				assert(piece.frame_index==Piece.MotionSheet.PER_VIEW+1)
			else:
				assert(piece.body.get_shader_parameter("joints")==idle_joints)
		piece.filter.a = 0.5
		piece.animate(0,1)
		assert(piece.body.get_shader_parameter("tint").a==0.5)
		piece.struck = true
		piece.animate(0,Piece.IMPACT)
		assert(piece.sprite.modulate.r>1)
		piece.struck = false
		unit.clear_status()
		piece.mark(unit,false,false,false,false,false,false,false)
		piece.animate(0.125,1)
		assert(piece.body.get_shader_parameter("status")==0 and not piece.body.next_pass)
		if piece.sheet:
			assert(piece.frame_index==Piece.MotionSheet.PER_VIEW+2)
		else:
			assert(piece.body.get_shader_parameter("joints")!=idle_joints)
		piece.free()
	for suffix: String in ["_front","_back"]:
		Battle.Style.textures.erase("sprites/static_test"+suffix)
	return true

# #93: summon tiles join the ground marks, and figures hide the marks behind them.
func test_marks_stay_under_figures() -> bool:
	const Style = Battle.Style
	assert(not Style.read_marks_on_top(null) and not Style.read_marks_on_top({}))
	assert(Style.read_marks_on_top({"marks_on_top":true}) and not Style.read_marks_on_top({"marks_on_top":"yes"}))
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(ui)
	ui.field.instant = true
	ui.choose_map(1)
	for unit: Battle.Unit in ui.state.units:
		unit.wait = 100
	ui.state.units[0].wait = 0
	ui.begin()
	var field = ui.field
	assert(field.hidden_marks != null)
	ui.select_cell(ui.actor.pos)
	ui.change(Battle.Phase.SUMMON)
	ui.choose("summon","earth_1")
	assert(ui.phase == Battle.Phase.TARGET and field.summoning and not field.stops.is_empty())
	field.draw_marks()
	var ground: int = field.marks.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	var hidden: int = field.hidden_marks.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	# Each summon tile has two rings, and the fill stays on the ground only.
	var ok: bool = hidden >= field.stops.size()*72 and ground > hidden
	ui.free()
	return ok
