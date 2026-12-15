extends RefCounted

const Visibility = preload("../game/battle/visibility.gd")

func test_front_first() -> bool:
	var depths: Dictionary[int,float] = {3:1.5,1:3.0,2:1.5,4:4.5}
	assert(Visibility.front_first(depths) == [4,1,3,2])
	for id: int in depths:
		depths[id] *= -1
	return Visibility.front_first(depths) == [3,2,1,4]

func test_hit_transparency_and_flip() -> bool:
	var mask := BitMap.new()
	mask.create(Vector2i(3,2))
	mask.set_bit(0,1,true)
	assert(Visibility.hit(mask,Vector2(0.9,1.1),false))
	assert(not Visibility.hit(mask,Vector2(0.9,1.1),true))
	assert(not Visibility.hit(mask,Vector2(-0.1,1.1),false))
	assert(not Visibility.hit(mask,Vector2(3,1.1),true))
	return Visibility.hit(mask,Vector2(2.9,1.1),true)

func test_occluders() -> bool:
	var order: Array[int] = [4,3,2,1]
	var bounds: Dictionary[int,Rect2] = {
		4:Rect2(10,0,10,10), 3:Rect2(2,4,5,10),
		2:Rect2(0,0,10,10), 1:Rect2(8,0,10,10)}
	var mask := BitMap.new()
	mask.create(Vector2i.ONE)
	mask.set_bit(0,0,true)
	var masks: Dictionary[int,BitMap] = {}
	var flips: Dictionary[int,bool] = {}
	for id: int in order:
		masks[id] = mask
		flips[id] = false
	assert(Visibility.occluders(order,bounds,[],masks,flips).is_empty())
	assert(Visibility.occluders(order,bounds,[4],masks,flips).is_empty())
	assert(Visibility.occluders(order,bounds,[2],masks,flips) == {3:true})
	return Visibility.occluders(order,bounds,[2,1],masks,flips) == {4:true,3:true,2:true}

func test_unite_idle_masks() -> bool:
	var cell := Vector2i(6,4)
	var first := BitMap.new()
	first.create(Vector2i(2,2))
	first.set_bit(0,0,true)
	var second := BitMap.new()
	second.create(Vector2i(2,1))
	second.set_bit(1,0,true)
	var united: Dictionary = Visibility.unite([{"at":Vector2i(1,1),"mask":first},{"at":Vector2i(3,2),"mask":second}],cell)
	var mask: BitMap = united.mask
	var origin: Vector2i = united.origin
	assert(origin==Vector2i(1,1))
	assert(mask.get_bitv(Vector2i(0,0)))
	assert(mask.get_bitv(Vector2i(3,1)))
	assert(not mask.get_bitv(Vector2i(2,0)))
	var again: Dictionary = Visibility.unite([{"at":Vector2i(3,2),"mask":second},{"at":Vector2i(1,1),"mask":first}],cell)
	assert(again.origin==origin and again.mask.get_true_bit_count()==mask.get_true_bit_count())
	var empty: Dictionary = Visibility.unite([],cell)
	return empty.mask.get_true_bit_count()==0

func test_idle_cover_contains_sheet_frames() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	var texture: Texture2D = preload("../game/battle/skin.gd").art("earth_3_motion","sprites")
	var sheet := Piece.MotionSheet.new(texture)
	for view: int in 2:
		var cover: Dictionary = sheet.covers[view]
		var stable: BitMap = cover.mask
		var cover_rect: Rect2 = cover.rect
		assert(stable.get_true_bit_count()>0)
		for local: int in Piece.MotionSheet.IDLE_FRAMES:
			var index := view*Piece.MotionSheet.PER_VIEW+local
			var frame: BitMap = sheet.masks[index]
			var cell := Vector2i(index%Piece.MotionSheet.COLUMNS,index/Piece.MotionSheet.COLUMNS)*Piece.MotionSheet.CELL
			var at: Vector2i = sheet.regions[index].position-cell
			for y: int in frame.get_size().y:
				for x: int in frame.get_size().x:
					if not frame.get_bit(x,y):
						continue
					var anchor := Vector2(at+Vector2i(x,y))-Vector2(Piece.MotionSheet.ANCHOR)
					var local_px: Vector2 = anchor-cover_rect.position
					assert(stable.get_bit(roundi(local_px.x),roundi(local_px.y)))
	return sheet.covers[0].rect.size.x>=1 and sheet.covers[1].rect.has_area()

func test_overlap_skips_transparent_padding() -> bool:
	var mask := BitMap.new()
	mask.create(Vector2i(3,1))
	mask.set_bit(0,0,true)
	var a := Rect2(0,0,3,1)
	var b := Rect2(0.9,0,3,1)
	assert(not Visibility.overlap(a,mask,false,b,mask,true))
	assert(Visibility.overlap(a,mask,false,b,mask,false))
	return not Visibility.overlap(a,mask,false,Rect2(5,0,3,1),mask,false)

func test_foreground_fade_with_battle_hud() -> bool:
	const Battle = preload("../game/battle/battle.gd")
	var tree := Engine.get_main_loop() as SceneTree
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	tree.root.add_child(ui)
	ui.field.instant = true
	ui.choose_map(1)
	var front := ui.state.create(0,"earth_6",Battle.Hex.neighbor(ui.state.units[0].pos,4))
	for unit: Battle.Unit in ui.state.units:
		unit.wait = 100
	ui.state.units[0].wait = 0
	ui.begin()
	var field := ui.field
	for piece: Battle.Field.Piece in field.pieces.values():
		piece.animate(0,1)
	for resolution: Vector2 in [Vector2(1280,720),Vector2(1920,1080),Vector2(2400,1350)]:
		ui.size = resolution
		for compact: bool in [false,true]:
			ui.compact = compact
			ui.layout()
			field.update_occlusion()
			assert(field.pieces[front.serial].faded)
			field.rotate_board()
			field.update_occlusion()
			assert(not field.pieces[front.serial].faded)
			field.rotate_board()
	ui.free()
	return true

func test_piece_pixel_size() -> bool:
	const Battle = preload("../game/battle/battle.gd")
	const Piece = Battle.Field.Piece
	const Style = Battle.Style
	var unit := preload("fixture.gd").new().battle().units[0]
	var original := Piece.new()
	original.build(unit,"master_00",Color.WHITE)
	original.face(3,1)
	assert(is_equal_approx(original.sprite.pixel_size,0.044))
	Style.config.piece_pixel_size = 0.022
	var small := Piece.new()
	small.build(unit,"master_00",Color.WHITE)
	small.face(3,1)
	assert(original.sheet==small.sheet and original.mask==small.mask)
	assert(is_equal_approx(small.world_height()*2,original.world_height()))
	assert(small.halo.mesh.outer_radius<original.halo.mesh.outer_radius)
	for mat: ShaderMaterial in [small.body,small.xray]:
		assert(is_equal_approx(mat.get_shader_parameter("pixel_size"),0.022))
	var lens := Battle.Field.Lens.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(lens)
	tree.root.add_child(original)
	tree.root.add_child(small)
	lens.position.z = 10
	assert((small.project(lens,small.cover_rect()).size*2).is_equal_approx(original.project(lens,original.cover_rect()).size))
	lens.sun.free()
	lens.free()
	original.free()
	small.free()
	Style.config.erase("piece_pixel_size")
	for invalid: Variant in [false,0,-0.01,"0.022",INF,NAN]:
		assert(Style.Pack.read_pixel_size(invalid,Piece.PIXEL,"test")==Piece.PIXEL)
	return true

func test_mixed_resolution_atlases() -> bool:
	const Battle = preload("../game/battle/battle.gd")
	const Piece = Battle.Field.Piece
	const Style = Battle.Style
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(ui)
	ui.field.instant = true
	ui.choose_map(1)
	var actor := ui.state.units[0]
	var other := ui.state.create(0,"earth_6",Battle.Hex.neighbor(actor.pos,3))
	var ids := ["legacy","dense"]
	var saved := Style.textures.duplicate()
	Style.config.piece_pixel_size = 0.022
	for i: int in 2:
		var image := Image.create(768,1152,false,Image.FORMAT_RGBA8)
		var size := Vector2i(20,40)*(i+1)
		for frame: int in 96:
			var foot := Vector2i(frame%8,frame/8)*96+Piece.MotionSheet.ANCHOR
			image.fill_rect(Rect2i(foot-Vector2i(size.x/2,size.y),size),Color.WHITE)
		var texture := ImageTexture.create_from_image(image)
		if i==0:
			texture.take_over_path("res://tests/legacy_motion.png")
		Style.textures["sprites/"+ids[i]+"_motion"] = texture
	var field := ui.field
	var names := ui.names.duplicate(true)
	names[0].art_id = ids[0]
	names[other.id].art_id = ids[1]
	field.load_board(ui.state,names,false)
	field.active = actor
	field.fit()
	field.refresh_marks()
	var old := field.pieces[actor.serial]
	var hd := field.pieces[other.serial]
	old.animate(0,1)
	hd.animate(0,1)
	assert(is_equal_approx(old.sprite.pixel_size,0.044) and is_equal_approx(hd.sprite.pixel_size,0.022))
	assert(absf(old.world_height()-hd.world_height())<0.04)
	assert(is_equal_approx(old.footprint,hd.footprint))
	for i: int in 2:
		field.update_occlusion()
		assert(not old.faded and not hd.faded)
		var point := hd.sprite.global_position+Vector3.UP*hd.world_height()*0.8
		assert(field.pick(field.lens.screen(point))==other.pos)
		field.rotate_board()
	other.pos = Battle.Hex.neighbor(actor.pos,4)
	field.refresh()
	field.update_occlusion()
	assert(hd.faded)
	Piece.sheets.erase(old.sprite.texture)
	Piece.sheets.erase(hd.sprite.texture)
	Style.textures = saved
	Style.config.erase("piece_pixel_size")
	ui.free()
	return true

# Paint the main sheet left of the anchor and the second sheet right of it,
# with different sizes, so a mirrored main frame cannot pass for the second.
func asymmetric_sheet(second: bool) -> ImageTexture:
	const Piece = preload("../game/battle/piece.gd")
	var image := Image.create(768,1152,false,Image.FORMAT_RGBA8)
	var at := Vector2i(2,-30) if second else Vector2i(-16,-40)
	var size := Vector2i(20,30) if second else Vector2i(12,40)
	for frame: int in 96:
		var foot := Vector2i(frame%8,frame/8)*96+Piece.MotionSheet.ANCHOR
		image.fill_rect(Rect2i(foot+at,size),Color.WHITE)
	return ImageTexture.create_from_image(image)

func test_alternate_motion_sheet() -> bool:
	const Piece = preload("../game/battle/piece.gd")
	const Style = preload("../game/battle/skin.gd")
	var unit := preload("fixture.gd").new().battle().units[0]
	var saved := Style.textures.duplicate()
	var main := asymmetric_sheet(false)
	var second := asymmetric_sheet(true)
	second.take_over_path("res://tests/asymmetric_sheet_alt.png")
	var normal := asymmetric_sheet(true)
	Style.textures["res://tests/asymmetric_sheet_alt_normal.png"] = normal
	Style.textures["sprites/asymmetric_motion"] = main
	Style.textures["sprites/asymmetric_sheet_alt"] = second
	Style.textures["sprites/plain_motion"] = main
	var piece := Piece.new()
	piece.build(unit,"asymmetric",Color.WHITE)
	var plain := Piece.new()
	plain.build(unit,"plain",Color.WHITE)
	assert(piece.sheet==plain.sheet and piece.alt and piece.alt.texture==second and not plain.alt)
	var frames := [Piece.Motion.IDLE,Piece.Motion.MOVE+3,Piece.Motion.ATTACK+5,Piece.Motion.CAST,Piece.Motion.HIT+2,Piece.Motion.FALL+7]
	var seen := {}
	for sign_x: int in [1,-1]:
		for facing: int in 6:
			var view := Piece.pose(facing,sign_x)
			piece.face(facing,sign_x)
			plain.face(facing,sign_x)
			var expected = piece.alt if view.y else piece.sheet
			seen[str(sign_x)+":"+str(view.y)] = true
			assert(piece.shown==expected and piece.sprite.texture==expected.texture and not piece.sprite.flip_h)
			assert(plain.shown==plain.sheet and plain.sprite.flip_h==bool(view.y))
			assert(piece.body.get_shader_parameter("pose")==expected.texture and piece.xray.get_shader_parameter("pose")==expected.texture)
			if view.y:
				assert(piece.body.get_shader_parameter("pose_normal")==normal)
			var cover: Rect2 = expected.covers[view.x].rect
			assert(piece.cover_mask()==expected.covers[view.x].mask and piece.cover_rect()==cover)
			for local: int in frames:
				piece.show_frame(local)
				plain.show_frame(local)
				var index := view.x*Piece.MotionSheet.PER_VIEW+local
				assert(piece.sprite.region_rect==Rect2(expected.regions[index]) and piece.mask==expected.masks[index])
				assert(piece.body.get_shader_parameter("mirrored")==false)
				assert(plain.body.get_shader_parameter("mirrored")==plain.sprite.flip_h)
				# Only the second sheet keeps the right-hand shape; mirroring keeps the main size.
				var size := Vector2(22,32) if view.y else Vector2(14,42)
				assert(piece.sprite.region_rect.size==size and plain.sprite.region_rect.size==Vector2(14,42))
				assert(piece.sprite.offset.x==float(expected.offsets[index].x))
			# Hits and falls driven by animation stay on the same sheet.
			piece.struck = true
			piece.animate(0,0.5)
			assert(piece.frame_index%Piece.MotionSheet.PER_VIEW>=Piece.Motion.HIT and piece.shown==expected)
			piece.struck = false
			piece.fallen = true
			piece.animate(0,0.9)
			assert(piece.frame_index%Piece.MotionSheet.PER_VIEW>=Piece.Motion.FALL and piece.shown==expected)
			piece.fallen = false
			piece.animate(0,1)
	assert(seen.size()==4)
	piece.free()
	plain.free()
	# A second sheet with another pixel size or layout falls back to mirroring.
	var dense := asymmetric_sheet(true)
	dense.take_over_path("res://tests/legacy_motion.png")
	Style.config.piece_pixel_size = 0.022
	Style.textures["sprites/dense_motion"] = main
	Style.textures["sprites/dense_sheet_alt"] = dense
	Style.textures["sprites/small_motion"] = main
	Style.textures["sprites/small_sheet_alt"] = ImageTexture.create_from_image(Image.create(96,96,false,Image.FORMAT_RGBA8))
	for id: String in ["dense","small"]:
		var fallback := Piece.new()
		fallback.build(unit,id,Color.WHITE)
		fallback.face(1,1)
		assert(not fallback.alt and fallback.shown==fallback.sheet and fallback.sprite.flip_h,id)
		fallback.free()
	Style.config.erase("piece_pixel_size")
	for texture: Texture2D in [main,second,dense]:
		Piece.sheets.erase(texture)
	Style.textures = saved
	return true
