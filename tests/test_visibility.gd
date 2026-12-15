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
