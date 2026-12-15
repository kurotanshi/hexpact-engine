extends "capture_window.gd"

const Main = preload("res://game/main.gd")
var scene: Main

class CaptureMain extends Main:
	func configure_window() -> void:
		# Ignore personal settings, including saved fullscreen and DPI scaling.
		pass

func _initialize() -> void:
	run.call_deferred()

func capture(id: String) -> void:
	await capture_path("ui_"+id)

func run() -> void:
	if not prepare_window():
		return
	scene = CaptureMain.new()
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(scene)
	if OS.get_cmdline_user_args().has("c4d"):
		scene.new_game()
		await capture("new_game")
		scene.prefs.lang = "en"
		scene.prefs.compact = true
		scene.new_game()
		scene.menu.select_job("class_06")
		await create_timer(0.3).timeout
		await capture("new_game_en_compact")
		quit(1 if failed else 0)
		return
	await capture("title")
	scene.new_game()
	await capture("new_game")
	scene.start()
	await capture("stages")
	scene.dialogue("pre")
	await capture("dialogue")
	quit(1 if failed else 0)
