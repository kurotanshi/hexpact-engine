extends SceneTree

const Pack = preload("../game/theme_pack.gd")

var failed: bool
var requested := Vector2i(1280,720)
var suffix := ""

func prepare_window() -> bool:
	# -- size=1920x1080 captures at 1x regardless of the monitor's backing scale.
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("size="):
			continue
		var parts := arg.trim_prefix("size=").split("x")
		if parts.size()!=2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or int(parts[0])<1280 or int(parts[1])<720:
			push_error("Expected size=WIDTHxHEIGHT (minimum 1280x720)")
			quit(1)
			return false
		requested = Vector2i(int(parts[0]),int(parts[1]))
		suffix = "_%dx%d"%[requested.x,requested.y]
	print("Theme: ",Pack.id)
	root.theme = Theme.new()
	root.theme.default_font = preload("../game/battle/skin.gd").fallback_font()
	root.mode = Window.MODE_WINDOWED
	root.size = requested
	return true

func capture_path(path: String) -> void:
	await process_frame
	if root.size!=requested or root.get_visible_rect().size!=Vector2(requested):
		push_error("Unexpected capture size: %s, requested %s"%[root.size,requested])
		failed = true
	if DisplayServer.get_name()=="headless":
		await process_frame
		print("Headless UI check (no PNG): ",path,suffix,requested)
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var directory := Pack.path(Pack.id,"art/samples")
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error!=OK:
		push_error(error_string(error))
		failed = true
		return
	var output := directory.path_join(path+suffix+".png")
	var result := image.save_png(output)
	print(output," ",image.get_size()," ",error_string(result))
	failed = failed or result!=OK or image.get_size()!=requested
