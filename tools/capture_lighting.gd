extends SceneTree

# Run this same script against both checkouts on a GPU with the demo theme.
# godot --path OLD --script ABSOLUTE_SCRIPT_PATH -- BASE.png
# godot --script res://tools/capture_lighting.gd -- BASE.png COMPARISON.png
const Piece = preload("res://game/battle/piece.gd")
const Style = Piece.Style
const SIZE := Vector2i(800,320)
const FLAGS := [0,4,2,1]
enum Row { DAY, NIGHT, LAMPS, REVERSE, HIT, HEAL, SELECT, FOG }
const TITLES := ["白天","夜晚","夜晚 + 暖色點光源","白天 + 鏡頭旋轉 180°","夜晚 + 受擊","夜晚 + 治療","夜晚 + 選取","白天 + 距離霧"]

var state := preload("res://tests/fixture.gd").new().battle()
var camera := Piece.Lens.new()
var lamps := Node3D.new()
var pieces: Array[Piece] = []

func _initialize() -> void:
	run.call_deferred()

func label(rect: Rect2, size: int) -> Label:
	var node := Label.new()
	node.add_theme_font_override("font",Style.fallback_font())
	node.add_theme_font_size_override("font_size",size)
	node.add_theme_color_override("font_color",Style.c("paper"))
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.position = rect.position
	node.size = rect.size
	root.add_child(node)
	return node

func setup() -> void:
	root.mode = Window.MODE_WINDOWED
	root.content_scale_size = Vector2i.ZERO
	root.size = SIZE
	root.add_child(camera)
	camera.configure()
	camera.attributes = null
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5.3
	camera.environment.fog_density = 0.045
	root.add_child(lamps)
	for i: int in FLAGS.size():
		var unit := state.units[i%2]
		var piece := Piece.new()
		root.add_child(piece)
		piece.build(unit,"master_00",Style.side(unit.side))
		pieces.append(piece)
		label(Rect2(i*200,275,200,42),21).text = ["原色","結凍","石化","金屬化"][i]
		var lamp := OmniLight3D.new()
		lamps.add_child(lamp)
		lamp.position = Vector3((i-1.5)*3.31,-1.36,0)+Vector3(-1.05,1.75,1.20)
		lamp.omni_range = 2.85
		lamp.light_color = Color("ffad61")
		lamp.light_energy = 3.3

func pose(row: int) -> void:
	lamps.visible = row==Row.LAMPS
	state.fixed_period = 1 if row in [Row.DAY,Row.REVERSE,Row.FOG] else 2
	camera.light(state)
	camera.environment.fog_enabled = row==Row.FOG
	camera.sign_x = -1 if row==Row.REVERSE else 1
	camera.rotation_degrees = Vector3(-Piece.Lens.PITCH,180 if row==Row.REVERSE else 0,0)
	camera.position = camera.basis.z*10
	for i: int in pieces.size():
		var unit := state.units[i%2]
		unit.flags = FLAGS[i]
		unit.remaining = 120 if unit.flags else 0
		var piece := pieces[i]
		# Keep the status columns aligned when looking from the opposite side.
		piece.position = Vector3((i-1.5)*3.31*camera.sign_x,-1.36,0)
		piece.face(3,camera.sign_x)
		piece.mark(unit,false,false,false,false,false,row==Row.SELECT,false)
		piece.struck = row==Row.HIT
		piece.healed = row==Row.HEAL
		piece.animate(0.0,Piece.IMPACT)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name()=="headless" or args.size() not in [1,2]:
		push_error("Use a GPU and pass -- BASE.png [COMPARISON.png]")
		quit(1)
		return
	var before := args.size()==1
	var size := Vector2i(SIZE.x,SIZE.y*TITLES.size())
	var image := Image.create(size.x if before else size.x*2+4,size.y,false,Image.FORMAT_RGB8)
	if not before:
		var baseline := Image.load_from_file(args[0])
		if not baseline or baseline.get_size()!=size or args[0]==args[1]:
			push_error("Expected a %s baseline and a different output path"%size)
			quit(1)
			return
		baseline.convert(Image.FORMAT_RGB8)
		image.blit_rect(baseline,Rect2i(Vector2i.ZERO,size),Vector2i.ZERO)
	setup()
	var title := label(Rect2(0,0,800,48),24)
	for row: int in TITLES.size():
		title.text = ("改前" if before else "改後")+"   /   "+TITLES[row]
		pose(row)
		for frame: int in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		var capture := root.get_texture().get_image()
		if capture.get_size()!=SIZE:
			push_error("Unexpected window size %s"%capture.get_size())
			quit(1)
			return
		capture.convert(Image.FORMAT_RGB8)
		image.blit_rect(capture,Rect2i(Vector2i.ZERO,SIZE),Vector2i(0 if before else SIZE.x+4,row*SIZE.y))
	var result := image.save_png(args[-1])
	print(args[-1]," ",image.get_size()," ",error_string(result))
	quit(0 if result==OK else 1)
