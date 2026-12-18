extends "fixture.gd"

const Battle = preload("../game/battle/battle.gd")
const Piece = Battle.Field.Piece
const Lens = Battle.Field.Lens
const Style = Battle.Style
const GROUNDING := {"shadow_strength":0.5,"shadow_length":1.6,"hop_height":0.12,"breath_amplitude":0.015}
const WATER := 6
const GRASS := 2

# Build a figure as a theme with a grounding block would, then restore the demo.
func grounded_piece(u: Unit, sign_x: int = 1) -> Piece:
	var saved: Dictionary = Piece.grounding
	Piece.grounding = GROUNDING.duplicate()
	var piece := Piece.new()
	piece.build(u,"missing",Color.WHITE)
	piece.face(u.facing,sign_x)
	Piece.grounding = saved
	return piece

func test_demo_has_no_grounding() -> bool:
	var piece := Piece.new()
	piece.build(battle().units[0],"missing",Color.WHITE)
	piece.face(0,1)
	piece.face(3,1)
	# Without a grounding block a turn is instant and nothing breathes or hops.
	assert(not piece.grounded and piece.caster==null and piece.ripple==null)
	assert(piece.shown_facing==3 and piece.turn_width()==1.0)
	piece.stride = 0.5
	assert(piece.breath()==1.0 and piece.hop()==0.0)
	assert(is_equal_approx(Lens.PITCH,41.0) and Style.Pack.grounding().is_empty())
	var lens := Lens.new()
	assert(not lens.sun_follows_clock)
	lens.sun.free()
	lens.free()
	piece.free()
	return true

func test_theme_values() -> bool:
	const Pack = Style.Pack
	assert(Pack.read_grounding(null).is_empty())
	assert(Pack.read_grounding([]).is_empty())
	var partial := Pack.read_grounding({"hop_height":0.1})
	assert(partial.size()==4 and is_equal_approx(partial.hop_height,0.1) and partial.shadow_strength==0.0)
	for invalid: Variant in [-0.1,2.0,"0.5",true,NAN,INF]:
		assert(Pack.read_grounding({"shadow_strength":invalid}).shadow_strength==0.0)
	var saved: Variant = Style.config.get("camera")
	var ok := true
	for case: Array in [[{"pitch":35},35.0],[{"pitch":19},41.0],[{"pitch":"35"},41.0],[{},41.0]]:
		Style.config.camera = case[0]
		ok = ok and is_equal_approx(Pack.camera_pitch(),case[1])
	if saved==null:
		Style.config.erase("camera")
	else:
		Style.config.camera = saved
	return ok

func test_sun_follows_clock() -> bool:
	var morning := Lens.sun_angles(8)
	var noon := Lens.sun_angles(12)
	var evening := Lens.sun_angles(17)
	assert(noon.x>morning.x and noon.x>evening.x and is_equal_approx(noon.x,56.0))
	assert(morning.y>0 and evening.y<0 and is_zero_approx(noon.y))
	var world := Node3D.new()
	var lens := Lens.new()
	world.add_child(lens)
	lens.configure()
	lens.sun_follows_clock = true
	var s := battle()
	s.fixed_period = -1
	var lengths := {}
	var directions := {}
	var saved: Dictionary = Piece.grounding
	Piece.grounding = GROUNDING.duplicate()
	for hour: int in [8,12,17]:
		s.clock = hour*60
		lens.light(s)
		assert(is_equal_approx(lens.sun_elevation(),Lens.sun_angles(hour).x))
		var shade := Piece.shading(lens,false)
		lengths[hour] = shade.length
		directions[hour] = shade.direction
	# Morning and evening shadows point to opposite sides and outgrow noon's.
	assert(lengths[12]<lengths[8] and lengths[12]<lengths[17])
	assert(directions[8].x*directions[17].x<0)
	# The moon and fixed indoor light keep their angles.
	s.clock = 22*60
	lens.light(s)
	var moon: Vector3 = lens.sun.rotation_degrees
	lens.sun_follows_clock = false
	lens.light(s)
	assert(moon.is_equal_approx(lens.sun.rotation_degrees))
	lens.sun_follows_clock = true
	s.clock = 8*60
	s.fixed_period = 1
	lens.light(s)
	var fixed: Vector3 = lens.sun.rotation_degrees
	var night := Piece.shading(lens,true)
	var day := Piece.shading(lens,false)
	Piece.grounding = saved
	world.free()
	return fixed.is_equal_approx(Vector3(-Lens.LIGHTS[1][0],Lens.DAY_YAW,0)) and night.soften>day.soften

func test_turn_narrows_then_swaps() -> bool:
	var piece := grounded_piece(battle().units[0])
	piece.face(0,1)
	piece.animate(0.2,0)
	piece.face(3,1)
	assert(piece.shown_facing==0 and piece.pending_facing==3)
	piece.animate(0.03,0)
	assert(is_equal_approx(piece.sprite.scale.x,0.5))
	piece.animate(0.04,0)
	assert(piece.shown_facing==3 and piece.sprite.scale.x<0.5)
	piece.animate(0.06,0)
	assert(piece.sprite.scale.x==1.0 and piece.turn_clock<0)
	# A camera rotation and reduced motion swap at once.
	piece.face(0,-1)
	assert(piece.shown_facing==0 and piece.turn_clock<0)
	piece.calm = true
	piece.face(3,-1)
	var ok: bool = piece.shown_facing==3 and piece.turn_width()==1.0
	piece.free()
	return ok

# #76: "hop" and "instant" turns never draw the figure narrower than normal.
func test_turn_styles_keep_width() -> bool:
	var piece := grounded_piece(battle().units[0])
	piece.turn_style = "hop"
	piece.face(0,1)
	piece.animate(0.2,0)
	var rest: float = piece.sprite.position.y
	piece.face(3,1)
	var narrowest := 1.0
	var highest := 0.0
	var swapped_at := -1.0
	for i: int in 12:
		piece.animate(0.01,0)
		narrowest = minf(narrowest,piece.sprite.scale.x)
		highest = maxf(highest,piece.sprite.position.y-rest)
		if swapped_at<0.0 and piece.shown_facing==3:
			swapped_at = piece.turn_clock
	var hop_ok: bool = narrowest==1.0 and highest>Piece.TURN_HOP*0.9 and is_equal_approx(piece.sprite.position.y,rest) \
		and swapped_at>=Piece.TURN_SWAP-0.011 and swapped_at<=Piece.TURN_SWAP+0.011
	piece.turn_style = "instant"
	piece.face(0,1)
	var instant_ok: bool = piece.shown_facing==0 and piece.turn_clock<0 and piece.turn_width()==1.0
	piece.free()
	var values: bool = Piece.turn_style_of(null)=="squash" and Piece.turn_style_of("hop")=="hop" \
		and Piece.turn_style_of("instant")=="instant" and Piece.turn_style_of("spin")=="squash" and Piece.turn_style_of(1)=="squash"
	return hop_ok and instant_ok and values

# Kuro's pick for #76: a drawn in-between view, <id>_turn.png, replaces the
# narrowing for the whole turn. Figures without one still narrow.
func turning_piece(id: String, turn: Texture2D, sheet: Texture2D = null) -> Piece:
	var saved := Style.textures.duplicate()
	Style.textures["sprites/"+id+"_turn"] = turn
	if sheet:
		Style.textures["sprites/"+id+"_motion"] = sheet
	var keep: Dictionary = Piece.grounding
	Piece.grounding = GROUNDING.duplicate()
	var piece := Piece.new()
	piece.build(battle().units[0],id,Color.WHITE)
	piece.face(0,1)
	Piece.grounding = keep
	Style.textures = saved
	return piece

func test_turn_picture_replaces_narrowing() -> bool:
	var turn := ImageTexture.create_from_image(Image.create(24,36,false,Image.FORMAT_RGBA8))
	var piece := turning_piece("turner",turn)
	var front: Texture2D = piece.sprite.texture
	piece.animate(0.2,0)
	piece.face(3,1)
	var view := Piece.pose(3,1)
	var shown: bool = piece.turning and piece.sprite.texture==turn and piece.sprite.flip_h==bool(view.y) \
		and piece.body.get_shader_parameter("pose")==turn and piece.mask==piece.turn_mask
	var widths := 1.0
	var during := true
	for i: int in 11:
		piece.animate(0.01,0)
		widths = minf(widths,piece.sprite.scale.x)
		during = during and piece.sprite.texture==turn
	piece.animate(0.02,0)
	var after: bool = not piece.turning and piece.shown_facing==3 and piece.sprite.texture!=turn and piece.turn_clock<0
	# Turning back mid-turn keeps the picture up, then shows the old view.
	piece.face(0,1)
	piece.animate(0.03,0)
	piece.face(3,1)
	piece.face(0,1)
	piece.animate(0.2,0)
	var back: bool = not piece.turning and piece.shown_facing==0 and piece.sprite.texture==front
	# A camera rotation drops the picture at once.
	piece.face(3,1)
	piece.face(3,-1)
	var rotated: bool = not piece.turning and piece.sprite.texture!=turn
	piece.free()
	return shown and during and widths==1.0 and after and back and rotated

func test_turn_picture_beside_motion_sheet() -> bool:
	var image := Image.create(768,1152,false,Image.FORMAT_RGBA8)
	for frame: int in 96:
		var foot := Vector2i(frame%8,frame/8)*96+Piece.MotionSheet.ANCHOR
		image.fill_rect(Rect2i(foot+Vector2i(-8,-40),Vector2i(16,40)),Color.WHITE)
	var sheet := ImageTexture.create_from_image(image)
	var cell := Image.create(96,96,false,Image.FORMAT_RGBA8)
	cell.fill_rect(Rect2i(Piece.MotionSheet.ANCHOR+Vector2i(-4,-38),Vector2i(14,38)),Color.WHITE)
	var turn := ImageTexture.create_from_image(cell)
	var piece := turning_piece("sheet_turner",turn,sheet)
	var loaded: bool = piece.sheet!=null and piece.turn_art==turn and piece.turn_offset==Vector2(-5,-1)
	piece.animate(0.2,0)
	piece.face(3,1)
	var framed: bool = piece.sprite.texture==turn and piece.sprite.region_rect==Rect2(piece.turn_region)
	piece.animate(0.06,0.5)
	framed = framed and piece.sprite.texture==turn
	piece.animate(0.1,0)
	var restored: bool = piece.sprite.texture==sheet and piece.shown==piece.sheet and piece.body.get_shader_parameter("pose")==sheet
	piece.free()
	# A picture of the wrong size beside a sheet is ignored, so the figure narrows.
	var wrong := turning_piece("wrong_turner",ImageTexture.create_from_image(Image.create(40,40,false,Image.FORMAT_RGBA8)),sheet)
	var ignored: bool = wrong.turn_art==null
	wrong.free()
	return loaded and framed and restored and ignored

# A guide sprite with no turn picture gets none: no placeholder token and no
# size warning (#82), with or without a motion sheet.
func test_guide_without_turn_picture() -> bool:
	var id: String = Style.config.advisor+"guide_turn_test"
	var saved := Style.textures.duplicate()
	var stand_ins := Style.stand_ins.duplicate()
	var image := Image.create(768,1152,false,Image.FORMAT_RGBA8)
	Style.textures["sprites/"+id+"_motion"] = ImageTexture.create_from_image(image)
	var keep: Dictionary = Piece.grounding
	Piece.grounding = GROUNDING.duplicate()
	var piece := Piece.new()
	piece.build(battle().units[0],id,Color.WHITE)
	var with_sheet: bool = piece.sheet!=null and piece.turn_art==null
	piece.free()
	Style.textures.erase("sprites/"+id+"_motion")
	var still := Piece.new()
	still.build(battle().units[0],id,Color.WHITE)
	var without_sheet: bool = still.sheet==null and still.turn_art==null
	still.free()
	# art() still draws its stand-in for other callers; own_art never does.
	var token: bool = Style.art(id+"_turn","sprites")!=null and Style.own_art(id+"_turn","sprites")==null
	Piece.grounding = keep
	Style.textures = saved
	Style.stand_ins = stand_ins
	var quiet: bool = not Piece.warned.keys().any(func(m: String) -> bool: return m.contains(id))
	return with_sheet and without_sheet and token and quiet

func test_breath_and_hop_stop() -> bool:
	var s := battle()
	var piece := grounded_piece(s.units[0])
	piece.elapsed = Piece.BREATH_PERIOD*0.25
	assert(is_equal_approx(piece.breath(),1.015))
	piece.calm = true
	assert(piece.breath()==1.0)
	piece.calm = false
	piece.fallen = true
	assert(piece.breath()==1.0)
	piece.fallen = false
	piece.stride = 0.5
	assert(piece.breath()==1.0 and is_equal_approx(piece.hop(),0.12))
	piece.calm = true
	assert(piece.hop()==0.0)
	piece.calm = false
	piece.settle(WATER)
	assert(piece.wading and piece.hop()==0.0 and is_equal_approx(piece.ground_offset(),-Piece.WADE))
	var flyer := grounded_piece(s.create(0,"earth_6",Vector2i(0,3)))
	flyer.stride = 0.5
	flyer.settle(WATER)
	var ok: bool = not flyer.wading and flyer.hop()==0.0 and flyer.ripple.visible==false
	piece.free()
	flyer.free()
	return ok

func test_wading_and_decor() -> bool:
	var piece := grounded_piece(battle().units[0])
	piece.settle(WATER)
	var water: ShaderMaterial = piece.ripple.material_override
	assert(piece.ripple.visible and not piece.shadow.visible)
	assert(is_equal_approx(water.get_shader_parameter("opacity"),0.55))
	piece.decor = Piece.Decor.REDUCED
	piece.settle(WATER)
	assert(is_equal_approx(water.get_shader_parameter("opacity"),0.275) and piece.tuft_count()==1)
	piece.calm = true
	piece.settle(WATER)
	assert(water.get_shader_parameter("speed")==0.0)
	piece.decor = Piece.Decor.OFF
	piece.settle(WATER)
	assert(not piece.ripple.visible and piece.shadow.visible and piece.tuft_count()==0)
	piece.decor = Piece.Decor.FULL
	piece.settle(GRASS)
	var ok: bool = piece.grassy and not piece.wading and piece.tuft_count()==3 and not piece.ripple.visible
	piece.free()
	return ok

func test_cast_shadow() -> bool:
	var s := battle()
	var piece := grounded_piece(s.units[0])
	piece.animate(0,1)
	piece.lit(Vector3(1,-1,0),1.6,0.5,1.0)
	assert(piece.caster.visible)
	var along := piece.caster.transform.basis.y
	assert(along.x>0 and is_zero_approx(along.y))
	var grounded_reach := piece.caster.position.x
	piece.lit(Vector3(1,-1,0),1.6,0.0,1.0)
	assert(not piece.caster.visible)
	# A flying figure's shadow starts farther out and is softer.
	var flyer := grounded_piece(s.create(0,"earth_6",Vector2i(0,3)))
	flyer.animate(0,1)
	flyer.lit(Vector3(1,-1,0),1.6,0.5,1.0)
	var soft: float = flyer.caster_material.get_shader_parameter("soften")
	var ok: bool = soft>1.0 and flyer.caster.position.x>=grounded_reach
	piece.free()
	flyer.free()
	return ok

# Picking and fading follow the theme's pitch, the camera side and the water line.
func test_pick_at_lower_pitch() -> bool:
	var saved_pitch := Lens.PITCH
	var saved_grounding: Dictionary = Piece.grounding
	Lens.PITCH = 35.0
	Piece.grounding = GROUNDING.duplicate()
	var ui := Battle.new()
	ui.size = Vector2(1280,720)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(ui)
	ui.field.instant = true
	ui.choose_map(1)
	var field := ui.field
	field.lens.sun_follows_clock = true
	var actor := ui.state.units[0]
	var other := ui.state.create(0,"earth_6",Battle.Hex.neighbor(actor.pos,3))
	field.load_board(ui.state,ui.names,false)
	field.active = actor
	field.fit()
	field.refresh()
	var piece := field.pieces[other.serial]
	assert(piece.grounded and is_equal_approx(Piece.upright(),1.0/cos(deg_to_rad(35.0))))
	var along := Vector3.ZERO
	for i: int in 2:
		piece.animate(0,1)
		field.update_occlusion()
		var point := piece.sprite.global_position+Vector3.UP*piece.world_height()*0.6
		assert(field.pick(field.lens.screen(point))==other.pos)
		# The shadow keeps its world direction when the board turns.
		assert(piece.caster.visible)
		var cast := piece.caster.global_transform.basis.y.normalized()
		assert(i==0 or cast.is_equal_approx(along))
		along = cast
		field.rotate_board()
	# A wading figure cannot be picked below the water line.
	var walker := field.pieces[actor.serial]
	walker.settle(WATER)
	walker.animate(0,1)
	var below := Vector3(walker.sprite.global_position.x,walker.water_level()-0.05,walker.sprite.global_position.z)
	var above := walker.sprite.global_position+Vector3.UP*walker.world_height()*0.5
	var ok: bool = not walker.covers(below,field.lens.sign_x)
	ok = ok and walker.covers(above,field.lens.sign_x)
	ui.free()
	Lens.PITCH = saved_pitch
	Piece.grounding = saved_grounding
	return ok
